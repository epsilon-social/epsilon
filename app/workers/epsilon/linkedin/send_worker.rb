# frozen_string_literal: true

module Epsilon
  module Linkedin
    # Crossposts one local status to the linked LinkedIn account: text,
    # real polls, 1-10 images, and followers-only → CONNECTIONS visibility.
    class SendWorker
      include Sidekiq::Worker
      include RoutingHelper

      sidekiq_options queue: 'epsilon_x', retry: 3

      # Single source of truth: Epsilon::Bridge::Limits (LinkedIn accepts
      # 20 images; Epsilon posts cap at 10 anyway).
      MAX_IMAGES = ::Epsilon::Bridge::Limits::EPSILON[:images][:max]

      POLL_MAX_OPTIONS      = ::Epsilon::Bridge::Limits::LINKEDIN[:poll][:max_options]
      POLL_MAX_OPTION_CHARS = ::Epsilon::Bridge::Limits::LINKEDIN[:poll][:option_chars]
      POLL_QUESTION_CHARS   = ::Epsilon::Bridge::Limits::LINKEDIN[:poll][:question_chars]
      POLL_DURATIONS        = [[1.day, 'ONE_DAY'], [3.days, 'THREE_DAYS'], [7.days, 'SEVEN_DAYS'], [14.days, 'FOURTEEN_DAYS']].freeze

      def perform(status_id)
        return unless Epsilon::Linkedin.enabled?
        return if ::Epsilon::Bridge.dev_muted?

        status = Status.find_by(id: status_id)
        return if status.nil? || !eligible?(status)

        # Video posts run on the dedicated epsilon_media queue.
        return VideoSendWorker.perform_async(status_id) if route_to_video?(status)

        @connection = ::Epsilon::LinkedinConnection.sendable_for(status.account_id).first
        return if @connection.nil?
        # Routing matrix: does this destination accept the post's origin?
        return unless @connection.accepts_origin?(::Epsilon::Bridge.origin_of(status))
        return if already_bridged?(status)
        return if expired_or_capped?(status)

        deliver!(status)
      end

      private

      def route_to_video?(status)
        instance_of?(Epsilon::Linkedin::SendWorker) && status.ordered_media_attachments.any? { |media| media.video? || media.gifv? }
      end

      def eligible?(status)
        status.local? &&
          bridgeable_visibility?(status) &&
          !status.reblog? &&
          !status.reply? &&
          status.quote.nil? &&
          !status.sensitive? &&
          status.spoiler_text.blank?
      end

      # Followers-only maps to CONNECTIONS (1st degree network): stricter
      # than Epsilon followers, so the imprecision always leaks toward FEWER
      # people. Unlisted and direct stay unbridged.
      def bridgeable_visibility?(status)
        status.public_visibility? || status.private_visibility?
      end

      def already_bridged?(status)
        ::Epsilon::LinkedinPostLink.exists?(status_id: status.id)
      end

      def expired_or_capped?(status)
        if @connection.token_expired?
          # Self-serve tokens (~60 days) have no refresh: the user must re-link.
          @connection.mark_error!('LinkedIn token expired — re-link needed')
          Rails.logger.warn("[EPSILON LINKEDIN] Connection ##{@connection.id} token expired, disabled")
          return true
        end

        if ::Epsilon::Bridge::Burst.new.frozen?(@connection.account_id)
          Rails.logger.warn("[EPSILON LINKEDIN] Bridges frozen (burst) for account ##{@connection.account_id}, send skipped")
          return true
        end

        # Unified product quota: a post already counted by the X sender is
        # the same quota unit — it passes, keeping the mirror complete.
        if quota.over_send_cap?(@connection.account_id, member: status.id)
          Rails.logger.warn("[EPSILON LINKEDIN] Daily send quota reached for account ##{@connection.account_id}")
          return true
        end

        false
      end

      def deliver!(status)
        poll_content = convertible_poll_content(status)
        text         = Formatter.post_text(status, include_poll: poll_content.nil?)
        content      = poll_content || image_content(status)
        return if text.blank? && content.nil?

        post_urn = @connection.client.create_post(
          author_urn: @connection.member_urn,
          text: text,
          visibility: status.public_visibility? ? 'PUBLIC' : 'CONNECTIONS',
          content: content
        )

        # poll: flagged so the edit propagation can skip poll posts
        # (LinkedIn forbids editing them) without a remote read.
        ::Epsilon::LinkedinPostLink.create!(
          connection: @connection, direction: :sent, status_id: status.id,
          linkedin_post_urn: post_urn.to_s, poll: poll_content.present?
        )
        budget.track_sent!(@connection)
        quota.track_sent!(@connection.account_id, status.id)

        Rails.logger.info("[EPSILON LINKEDIN] Sent status ##{status.id} as #{post_urn}")
      rescue Client::ApiError => e
        handle_api_error(e, status)
      rescue ActiveRecord::RecordNotUnique
        # Concurrent/retried job already recorded the link.
      end

      # A single-choice Epsilon poll with >= 1 day left becomes a REAL
      # LinkedIn poll, duration rounded UP to their fixed set. Otherwise nil
      # and the formatter renders hard text. Votes are never synced (two
      # independent ballots, same decision as the X bridge).
      def convertible_poll_content(status)
        poll = status.preloadable_poll
        return nil if poll.nil? || poll.multiple? || poll.expires_at.nil?

        remaining = poll.expires_at - Time.current
        return nil if remaining < 1.day

        options  = poll.options.map(&:to_s)
        question = status.text.to_s.strip.truncate(POLL_QUESTION_CHARS, omission: '…')
        return nil if question.blank?
        return nil unless options.size.between?(2, POLL_MAX_OPTIONS)
        return nil if options.any? { |option| option.length > POLL_MAX_OPTION_CHARS }

        duration = POLL_DURATIONS.find { |limit, _| remaining <= limit }&.last || POLL_DURATIONS.last.last

        { poll: { question: question, options: options.map { |option| { text: option } }, settings: { duration: duration } } }
      end

      # 1 image => content.media, 2-10 => content.multiImage. A failed
      # upload degrades to the remaining images (or text-only) — fail-open,
      # same philosophy as the X bridge.
      def image_content(status)
        uploaded = status.ordered_media_attachments.select(&:image?).first(MAX_IMAGES).filter_map do |attachment|
          upload_attachment(attachment)
        end

        case uploaded.size
        when 0 then nil
        when 1 then { media: uploaded.first }
        else { multiImage: { images: uploaded } }
        end
      end

      def upload_attachment(attachment)
        url      = full_asset_url(attachment.file.url(:original))
        response = HTTP.timeout(connect: 10, read: 30).get(url)
        raise Client::ApiError.new(response.code, 'media download failed') unless response.status.success?

        urn = nil
        Tempfile.create(binmode: true) do |file|
          file.write(response.body.to_s)
          file.rewind
          urn = @connection.client.upload_image(file, owner_urn: @connection.member_urn)
        end

        { id: urn, altText: attachment.description.presence }.compact
      rescue Client::ApiError, HTTP::Error => e
        Rails.logger.warn("[EPSILON LINKEDIN] Image upload failed for attachment ##{attachment.id}: #{e.message}")
        nil
      end

      def handle_api_error(error, status)
        if error.unauthorized?
          @connection.mark_error!(error.message)
          Rails.logger.error("[EPSILON LINKEDIN] Connection ##{@connection.id} unauthorized, disabled")
        elsif error.http_status == 422 && error.body.to_s.include?('duplicate')
          Rails.logger.warn("[EPSILON LINKEDIN] Duplicate post for status ##{status.id}, skipping")
        else
          raise error
        end
      end

      def budget
        @budget ||= Budget.new
      end

      def quota
        @quota ||= ::Epsilon::Bridge::Quota.new
      end
    end
  end
end
