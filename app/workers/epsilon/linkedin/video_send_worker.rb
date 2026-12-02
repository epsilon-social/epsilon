# frozen_string_literal: true

module Epsilon
  module Linkedin
    # Video crossposts to LinkedIn, on the dedicated epsilon_media queue.
    # Inherits every gate from SendWorker (eligibility, routing matrix,
    # quota, burst). Same failure policy as the X twin: no degraded copy,
    # the author is mailed with the reason.
    class VideoSendWorker < SendWorker
      sidekiq_options queue: 'epsilon_media', retry: 1

      # Single source of truth: Epsilon::Bridge::Limits.
      MIN_DURATION = ::Epsilon::Bridge::Limits::LINKEDIN[:video][:min_duration].to_f
      MAX_DURATION = ::Epsilon::Bridge::Limits::LINKEDIN[:video][:max_duration].to_f

      sidekiq_retries_exhausted do |msg, _exception|
        status = Status.find_by(id: msg['args'].first)
        ::Epsilon::BridgeMailer.with(recipient: status.account).video_not_published('LinkedIn', 'processing_failed').deliver_later if status
      end

      private

      def deliver!(status)
        video = status.ordered_media_attachments.find { |media| media.video? || media.gifv? }
        return super if video.nil?

        duration = video.file.meta&.dig('original', 'duration').to_f
        if duration.positive? && (duration < MIN_DURATION || duration > MAX_DURATION)
          notify_failure!(status, 'too_short_linkedin')
          return
        end

        text      = Formatter.post_text(status)
        video_urn = upload_video!(video)
        post_urn  = @connection.client.create_post(
          author_urn: @connection.member_urn,
          text: text,
          visibility: status.public_visibility? ? 'PUBLIC' : 'CONNECTIONS',
          content: { media: { id: video_urn } }
        )

        ::Epsilon::LinkedinPostLink.create!(connection: @connection, direction: :sent, status_id: status.id, linkedin_post_urn: post_urn.to_s)
        budget.track_sent!(@connection)
        quota.track_sent!(@connection.account_id, status.id)

        Rails.logger.info("[EPSILON LINKEDIN] Sent video status ##{status.id} as #{post_urn}")
      rescue Client::ApiError => e
        handle_api_error(e, status)
      rescue ActiveRecord::RecordNotUnique
        # Concurrent/retried job already recorded the link.
      end

      def upload_video!(video)
        url      = full_asset_url(video.file.url(:original))
        response = HTTP.timeout(connect: 10, read: 120).get(url)
        raise Client::ApiError.new(response.code, 'video download failed') unless response.status.success?

        video_urn = nil
        Tempfile.create(binmode: true) do |file|
          file.write(response.body.to_s)
          file.rewind
          video_urn = @connection.client.upload_video(file, owner_urn: @connection.member_urn, file_size: file.size)
        end

        video_urn
      end

      def notify_failure!(status, reason)
        Rails.logger.warn("[EPSILON LINKEDIN] Video of status ##{status.id} not published (#{reason})")
        ::Epsilon::BridgeMailer.with(recipient: status.account).video_not_published('LinkedIn', reason).deliver_later
      end
    end
  end
end
