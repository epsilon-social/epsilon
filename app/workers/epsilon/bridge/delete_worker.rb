# frozen_string_literal: true

module Epsilon
  module Bridge
    # Mirrors a local deletion on every bridged copy — a deleted Epsilon post
    # must not survive on linked platforms. LinkedIn is free and idempotent;
    # X bills ~$0.01 per deletion (tracked in the ledger, never blocked by
    # user quotas). Runs AFTER the local status row is gone: everything is
    # keyed on the surviving mapping rows.
    class DeleteWorker
      include Sidekiq::Worker

      sidekiq_options queue: 'epsilon_x', retry: 3

      def perform(status_id)
        delete_on_linkedin!(status_id)
        delete_on_x!(status_id)
      end

      private

      def delete_on_linkedin!(status_id)
        return unless ::Epsilon::Linkedin.enabled?

        link = ::Epsilon::LinkedinPostLink.find_by(status_id: status_id, direction: :sent)
        return if link.nil?

        connection = link.connection
        return if connection.token_expired?

        connection.client.delete_post(link.linkedin_post_urn)
        ::Epsilon::LinkedinOperationRollup.track!(connection.id, :deletes)
        link.destroy

        Rails.logger.info("[EPSILON BRIDGE] Deleted LinkedIn copy #{link.linkedin_post_urn} of status ##{status_id}")
      rescue ::Epsilon::Linkedin::Client::ApiError => e
        raise e unless e.http_status == 404 || e.unauthorized?

        link.destroy
      end

      def delete_on_x!(status_id)
        return unless ::Epsilon::X.enabled?

        link = ::Epsilon::XPostLink.find_by(status_id: status_id, direction: :sent)
        return if link.nil?

        connection = link.connection
        return unless connection.status_active?

        connection.client.delete_tweet(link.tweet_id)
        budget.track_delete!(connection)
        link.destroy

        Rails.logger.info("[EPSILON BRIDGE] Deleted X copy ##{link.tweet_id} of status ##{status_id}")
      rescue ::Epsilon::X::Client::ApiError => e
        # 404 = already gone; unauthorized = dead token (the unlink path
        # handles the connection) — both mean nothing left to mirror.
        raise e unless e.http_status == 404 || e.unauthorized?

        link.destroy
      end

      def budget
        @budget ||= ::Epsilon::X::Budget.new
      end
    end
  end
end
