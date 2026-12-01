# frozen_string_literal: true

module Epsilon
  module Bridge
    # Propagates a local status edit to its bridged copies. LinkedIn only in
    # v1: their PARTIAL_UPDATE is unrestricted, while X edits require a
    # Premium author inside a 60-minute window (chapter-3 decision). Text
    # only — remote media/polls are immutable, same v1 simplification as the
    # X receive side.
    class EditWorker
      include Sidekiq::Worker

      sidekiq_options queue: 'epsilon_x', retry: 2

      def perform(status_id)
        status = Status.find_by(id: status_id)
        return if status.nil? || !status.local?

        propagate_to_linkedin!(status)
      end

      private

      def propagate_to_linkedin!(status)
        return unless ::Epsilon::Linkedin.enabled?

        link = ::Epsilon::LinkedinPostLink.find_by(status_id: status.id, direction: :sent)
        return if link.nil? || link.poll?

        connection = link.connection
        return unless connection.status_active?
        return if connection.token_expired?

        connection.client.update_post_commentary(link.linkedin_post_urn, ::Epsilon::Linkedin::Formatter.post_text(status))
        ::Epsilon::LinkedinOperationRollup.track!(connection.id, :edits)

        Rails.logger.info("[EPSILON BRIDGE] Edit of status ##{status.id} propagated to #{link.linkedin_post_urn}")
      rescue ::Epsilon::Linkedin::Client::ApiError => e
        handle_linkedin_error(e, connection, link)
      end

      def handle_linkedin_error(error, connection, link)
        if error.unauthorized?
          connection.mark_error!(error.message)
          Rails.logger.error("[EPSILON BRIDGE] LinkedIn connection ##{connection.id} unauthorized during edit, disabled")
        elsif error.http_status == 404
          # The user deleted the LinkedIn copy themselves: forget the mapping.
          link.destroy
        else
          raise error
        end
      end
    end
  end
end
