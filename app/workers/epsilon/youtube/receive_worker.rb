# frozen_string_literal: true

module Epsilon
  module Youtube
    # Imports one YouTube video as a local Epsilon post (title + watch link;
    # Epsilon's preview card renders the thumbnail and player). Idempotent
    # on video_id, so WebSub re-pushes (title edits) and the RSS safety poll
    # never duplicate. The imported post is origin 'youtube', so the routing
    # matrix decides whether it flows onward to X / LinkedIn.
    class ReceiveWorker
      include Sidekiq::Worker

      sidekiq_options queue: 'epsilon_x', retry: 2

      WATCH_URL = 'https://www.youtube.com/watch?v=%s'

      def perform(connection_id, video_id, title = nil)
        return unless Epsilon::Youtube.enabled?
        return if Epsilon::Bridge.dev_muted?

        @connection = Epsilon::YoutubeConnection.receivable.find_by(id: connection_id)
        return if @connection.nil? || video_id.blank?
        return if Epsilon::Bridge::Burst.new.frozen?(@connection.account_id)
        return if Epsilon::YoutubePostLink.exists?(video_id: video_id)

        quota = Epsilon::Bridge::Quota.new
        return if quota.over_receive_cap?(@connection.account_id, member: video_id)

        import!(video_id, title, quota)
      end

      private

      def import!(video_id, title, quota)
        text   = [title.presence, format(WATCH_URL, video_id)].compact.join("\n\n")
        status = PostStatusService.new.call(@connection.account, text: text, language: @connection.account.user&.locale)

        Epsilon::YoutubePostLink.create!(connection: @connection, direction: :received, status_id: status.id, video_id: video_id)
        @connection.update!(last_video_id: video_id)
        quota.track_received!(@connection.account_id, video_id)
        Epsilon::YoutubeOperationRollup.track!(@connection.id)

        Rails.logger.info("[EPSILON YOUTUBE] Imported video #{video_id} as status ##{status.id}")
      rescue ActiveRecord::RecordNotUnique
        # Concurrent/retried job already recorded the link.
      end
    end
  end
end
