# frozen_string_literal: true

module Epsilon
  module Linkedin
    # LinkedIn sends no webhook and no notification when a member revokes
    # the app from their settings: without this, a silent revocation only
    # surfaces at the next post attempt (or at the local 60-day expiry).
    # An hourly, free userinfo call per connection closes that blind spot —
    # same pattern as the X weekly profile refresh.
    class HealthCheckWorker
      include Sidekiq::Worker

      sidekiq_options queue: 'epsilon_x', retry: 1

      def perform(connection_id)
        return unless Epsilon::Linkedin.enabled?

        connection = ::Epsilon::LinkedinConnection.status_active.find_by(id: connection_id)
        return if connection.nil? || connection.token_expired?

        connection.client.userinfo
      rescue Client::ApiError => e
        raise e unless e.unauthorized?

        connection.mark_error!('Access revoked on LinkedIn side — re-link needed')
        Rails.logger.warn("[EPSILON LINKEDIN] Connection ##{connection.id} revoked on LinkedIn side, disabled")
      end
    end

    # Fans out one health check per active connection, hourly.
    class HealthCheckScheduler
      include Sidekiq::Worker

      sidekiq_options queue: 'scheduler', retry: 0

      def perform
        return unless Epsilon::Linkedin.enabled?

        ::Epsilon::LinkedinConnection.status_active.find_each do |connection|
          HealthCheckWorker.perform_async(connection.id)
        end
      end
    end
  end
end
