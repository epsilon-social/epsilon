# frozen_string_literal: true

module Epsilon
  module Youtube
    # Safety net behind WebSub (push has no memory: a missed notification is
    # gone). Every 30 min, read each channel's free public RSS feed and
    # enqueue the receive worker for any video not yet imported. Also
    # renews subscriptions whose lease is about to expire.
    class PollScheduler
      include Sidekiq::Worker

      sidekiq_options queue: 'scheduler', retry: 0

      FEED_URL = 'https://www.youtube.com/xml/feeds/videos.xml?channel_id=%s'

      def perform
        return unless Epsilon::Youtube.enabled?

        Epsilon::YoutubeConnection.receivable.find_each do |connection|
          renew_if_due(connection)
          poll(connection)
        rescue => e
          Rails.logger.warn("[EPSILON YOUTUBE] Poll failed for channel #{connection.channel_id}: #{e.message}")
        end
      end

      private

      def renew_if_due(connection)
        return if connection.lease_expires_at.present? && connection.lease_expires_at > 2.days.from_now

        Subscriber.subscribe!(connection)
      end

      def poll(connection)
        response = HTTP.timeout(connect: 10, read: 30).get(format(FEED_URL, connection.channel_id))
        return unless response.status.success?

        # Newest first in the feed; enqueue oldest→newest so last_video_id
        # advances sanely. Only the most recent few matter.
        body = response.body.to_s
        body.scan(%r{<entry>.*?<yt:videoId>([^<]+)</yt:videoId>.*?<title>([^<]*)</title>}m).first(10).reverse_each do |video_id, title|
          next if Epsilon::YoutubePostLink.exists?(video_id: video_id)

          ReceiveWorker.perform_async(connection.id, video_id, title.strip)
        end
      end
    end
  end
end
