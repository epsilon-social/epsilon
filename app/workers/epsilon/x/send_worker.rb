# frozen_string_literal: true

module Epsilon
  module X
    # Crossposts one local status to the linked X account. Enqueued from
    # Epsilon::FanOutOnWriteServiceExtension, i.e. only once a status actually
    # goes out to feeds — a pending_ai status can never reach this worker
    # before approval.
    class SendWorker
      include Sidekiq::Worker
      include RoutingHelper

      sidekiq_options queue: 'epsilon_x', retry: 3

      # Single source of truth: Epsilon::Bridge::Limits.
      MAX_IMAGES = Epsilon::Bridge::Limits::X[:images][:max]

      X_POLL_MAX_OPTIONS      = Epsilon::Bridge::Limits::X[:poll][:max_options]
      X_POLL_MAX_OPTION_CHARS = Epsilon::Bridge::Limits::X[:poll][:option_chars]
      X_POLL_DURATION_RANGE   = Epsilon::Bridge::Limits::X[:poll][:duration_minutes]

      def perform(status_id)
        return unless Epsilon::X.enabled?
        # Dev safety: real platform calls from a dev machine require an
        # explicit opt-in (one accidental console flag once published a
        # whole test session to a real LinkedIn profile).
        return if Epsilon::Bridge.dev_muted?

        status = Status.find_by(id: status_id)
        return if status.nil? || !eligible?(status)

        # Video posts run on the dedicated epsilon_media queue: uploads and
        # their processing polls must never occupy a bridge thread.
        return VideoSendWorker.perform_async(status_id) if route_to_video?(status)

        @connection = Epsilon::XConnection.sendable_for(status.account_id).first
        return if @connection.nil?
        # Routing matrix: does this destination accept the post's origin?
        return unless @connection.accepts_origin?(Epsilon::Bridge.origin_of(status))
        return if already_bridged?(status)
        return if over_caps?

        deliver!(status)
      rescue TokenRefresher::RefreshError => e
        # Revoked => connection already flagged, nothing to retry. Transient
        # refresh failures bubble up for the normal Sidekiq retry.
        raise e unless @connection.reload.status_revoked?

        Rails.logger.error("[EPSILON X] Connection ##{@connection.id} revoked, dropping send for status ##{status_id}")
      end

      private

      def route_to_video?(status)
        instance_of?(Epsilon::X::SendWorker) && status.ordered_media_attachments.any? { |media| media.video? || media.gifv? }
      end

      # Polls are NOT skipped: convertible ones become real X polls, the rest
      # are rendered as hard text by the formatter. Quotes are skipped like
      # replies: the quoted content does not exist on X, the comment alone
      # has no context.
      def eligible?(status)
        status.local? &&
          status.public_visibility? &&
          !status.reblog? &&
          !status.reply? &&
          status.quote.nil? &&
          !status.sensitive? &&
          status.spoiler_text.blank?
      end

      # Anti-loop: a status created by the receive pipeline must never be sent
      # back to X; idempotence: a status already sent must not be sent twice.
      def already_bridged?(status)
        Epsilon::XPostLink.exists?(status_id: status.id)
      end

      def over_caps?
        if budget.over_global_cap?
          Rails.logger.error('[EPSILON X] Global daily ops cap reached, refusing to send')
          return true
        end

        if frozen?
          Rails.logger.warn("[EPSILON X] Bridges frozen (burst) for account ##{@connection.account_id}, send skipped")
          return true
        end

        # Unified product quota: counted once per post across all bridges.
        if quota.over_send_cap?(@connection.account_id)
          Rails.logger.warn("[EPSILON X] Daily send quota reached for account ##{@connection.account_id}")
          return true
        end

        false
      end

      def deliver!(status)
        x_poll    = convertible_poll(status)
        text      = Formatter.tweet_text(status, premium: @connection.premium?, include_poll: x_poll.nil?)
        media_ids = x_poll ? [] : upload_images(status)

        return if text.blank? && media_ids.empty?

        response = @connection.client.create_tweet(text: text, media_ids: media_ids, poll: x_poll)
        tweet_id = response.dig('data', 'id')

        Epsilon::XPostLink.create!(connection: @connection, direction: :sent, status_id: status.id, tweet_id: tweet_id)
        # Posts carrying a URL are billed 0.20 $ instead of 0.015 $: the
        # distinction feeds the cost dashboard (and chapter-3 pricing data).
        budget.track!(@connection, :sent, with_link: text.match?(%r{https?://}))
        quota.track_sent!(@connection.account_id, status.id)

        Rails.logger.info("[EPSILON X] Sent status ##{status.id} as tweet ##{tweet_id}")
      rescue Client::ApiError => e
        handle_api_error(e, status)
      rescue ActiveRecord::RecordNotUnique
        # A concurrent/retried job already recorded the link — nothing to do.
      end

      def handle_api_error(error, status)
        if error.duplicate_content?
          # Already on X (lost link row or external repost): treat as success,
          # never burn paid retries on it.
          Rails.logger.warn("[EPSILON X] Duplicate tweet for status ##{status.id}, skipping")
        elsif error.unauthorized?
          @connection.mark_error!(error.message)
          Rails.logger.error("[EPSILON X] Connection ##{@connection.id} unauthorized, disabled")
        else
          raise error
        end
      end

      # An Epsilon poll becomes a REAL X poll when X constraints allow it;
      # otherwise nil and the formatter renders it as hard text. Votes are
      # never synced either way (two independent ballots by design).
      def convertible_poll(status)
        poll = status.preloadable_poll
        return nil if poll.nil? || poll.multiple? || poll.expires_at.nil?

        minutes = ((poll.expires_at - Time.current) / 60).floor
        return nil unless X_POLL_DURATION_RANGE.cover?(minutes)
        return nil if poll.options.size > X_POLL_MAX_OPTIONS
        return nil if poll.options.any? { |option| option.length > X_POLL_MAX_OPTION_CHARS }

        { options: poll.options, duration_minutes: minutes }
      end

      # Failed image uploads degrade to a text-only tweet (fail-open, same
      # philosophy as the AI moderation pipeline).
      def upload_images(status)
        status.ordered_media_attachments.select(&:image?).first(MAX_IMAGES).filter_map do |attachment|
          upload_image(attachment)
        end
      end

      def upload_image(attachment)
        url      = full_asset_url(attachment.file.url(:original))
        response = HTTP.timeout(connect: 10, read: 30).get(url)
        raise Client::ApiError.new(response.code, 'media download failed') unless response.status.success?

        Tempfile.create(binmode: true) do |file|
          file.write(response.body.to_s)
          file.rewind
          @connection.client.upload_media(file, attachment.file_content_type)
        end
      rescue Client::ApiError, HTTP::Error => e
        Rails.logger.warn("[EPSILON X] Image upload failed for attachment ##{attachment.id}: #{e.message}")
        nil
      end

      def budget
        @budget ||= Budget.new
      end

      def quota
        @quota ||= Epsilon::Bridge::Quota.new
      end

      def frozen?
        Epsilon::Bridge::Burst.new.frozen?(@connection.account_id)
      end
    end
  end
end
