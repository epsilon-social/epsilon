# frozen_string_literal: true

module Epsilon
  module X
    # Video crossposts, on the dedicated epsilon_media queue: the chunked
    # upload plus X's async processing can take minutes and must never
    # occupy a bridge thread. Inherits every gate from SendWorker
    # (eligibility, routing matrix, quotas, burst).
    #
    # Failure policy (product decision 02/12): NO degraded text-only copy.
    # After the retry, nothing is published on X and the author receives a
    # branded mail saying which post, which platform and why.
    class VideoSendWorker < SendWorker
      sidekiq_options queue: 'epsilon_media', retry: 1

      # Single source of truth: Epsilon::Bridge::Limits.
      MAX_DURATION_STANDARD = Epsilon::Bridge::Limits::X[:video][:max_duration].to_f
      MAX_DURATION_PREMIUM  = Epsilon::Bridge::Limits::X[:video][:premium_max_duration].to_f

      sidekiq_retries_exhausted do |msg, _exception|
        status = Status.find_by(id: msg['args'].first)
        ::Epsilon::BridgeMailer.with(recipient: status.account).video_not_published('X', 'processing_failed').deliver_later if status
      end

      private

      def deliver!(status)
        video = status.ordered_media_attachments.find { |media| media.video? || media.gifv? }
        return super if video.nil?

        unless duration_ok?(video)
          notify_failure!(status, 'too_long_x')
          return
        end

        text     = Formatter.tweet_text(status, premium: @connection.premium?, include_poll: true)
        media_id = upload_video!(video)
        response = @connection.client.create_tweet(text: text, media_ids: [media_id])
        tweet_id = response.dig('data', 'id')

        Epsilon::XPostLink.create!(connection: @connection, direction: :sent, status_id: status.id, tweet_id: tweet_id)
        budget.track!(@connection, :sent, with_link: text.match?(%r{https?://}))
        quota.track_sent!(@connection.account_id, status.id)

        Rails.logger.info("[EPSILON X] Sent video status ##{status.id} as tweet ##{tweet_id}")
      rescue Client::ApiError => e
        handle_api_error(e, status)
      rescue ActiveRecord::RecordNotUnique
        # A concurrent/retried job already recorded the link.
      end

      def upload_video!(video)
        url      = full_asset_url(video.file.url(:original))
        response = HTTP.timeout(connect: 10, read: 120).get(url)
        raise Client::ApiError.new(response.code, 'video download failed') unless response.status.success?

        media_id = nil
        Tempfile.create(binmode: true) do |file|
          file.write(response.body.to_s)
          file.rewind
          media_id = @connection.client.upload_video(
            file,
            total_bytes: file.size,
            category: video.gifv? ? 'tweet_gif' : 'tweet_video'
          )
        end

        media_id
      end

      def duration_ok?(video)
        duration = video.file.meta&.dig('original', 'duration').to_f
        return true if duration.zero? # unknown duration: let X decide

        duration <= (@connection.premium? ? MAX_DURATION_PREMIUM : MAX_DURATION_STANDARD)
      end

      # Pre-guard failures are final (no retry would change the duration):
      # mail immediately instead of raising.
      def notify_failure!(status, reason)
        Rails.logger.warn("[EPSILON X] Video of status ##{status.id} not published (#{reason})")
        ::Epsilon::BridgeMailer.with(recipient: status.account).video_not_published('X', reason).deliver_later
      end
    end
  end
end
