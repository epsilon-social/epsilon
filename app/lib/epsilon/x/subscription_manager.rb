# frozen_string_literal: true

module Epsilon
  module X
    # Per-connection post.create subscriptions on the registered webhook.
    # Failures are logged, never raised: the fallback poll is the safety
    # net, so a missing subscription only means higher latency — linking,
    # toggling and unlinking must never break on a subscription hiccup.
    class SubscriptionManager
      class << self
        # Aligns the XAA subscription with the connection's current intent;
        # idempotent, so callers can invoke it after any state change.
        def sync!(connection)
          if connection.status_active? && connection.receive_enabled?
            subscribe!(connection)
          else
            unsubscribe!(connection)
          end
        end

        def subscribe!(connection)
          return false unless Epsilon::X.enabled? && WebhookRegistrar.configured?
          return true if connection.x_subscription_id.present?

          # Observed in the wild (01/12/2026): the create response does not
          # carry the subscription id — the list endpoint is the source of
          # truth. Same fallback self-heals an already-existing subscription.
          subscription_id = create_subscription(connection) || remote_subscription_id(connection)
          return false if subscription_id.blank?

          connection.update!(x_subscription_id: subscription_id, webhook_subscribed_at: Time.current)
          true
        rescue HTTP::Error => e
          Rails.logger.warn("[EPSILON X] Subscribe failed for connection ##{connection.id}: #{e.message}")
          false
        end

        def unsubscribe!(connection)
          return true if connection.x_subscription_id.blank?

          AppApi.request(:delete, "/2/activity/subscriptions/#{connection.x_subscription_id}")
          forget_subscription!(connection)
          true
        rescue Client::ApiError => e
          # 404 = already gone on X's side; mirror that locally.
          return forget_subscription!(connection) if e.http_status == 404

          Rails.logger.warn("[EPSILON X] Unsubscribe failed for connection ##{connection.id}: #{e.message}")
          false
        rescue HTTP::Error => e
          Rails.logger.warn("[EPSILON X] Unsubscribe failed for connection ##{connection.id}: #{e.message}")
          false
        end

        private

        def create_subscription(connection)
          data = AppApi.request(:post, '/2/activity/subscriptions', json: {
            event_type: 'post.create',
            filter: { user_id: connection.x_user_id.to_s },
            webhook_id: WebhookRegistrar.webhook_id,
            tag: "epsilon-connection-#{connection.id}",
          }).fetch('data', {})

          (data['id'] || data['subscription_id']).presence
        rescue Client::ApiError => e
          # Fall through to the list lookup: a duplicate-subscription error
          # still means "subscribed".
          Rails.logger.warn("[EPSILON X] Subscription create for ##{connection.id}: #{e.message}")
          nil
        end

        def remote_subscription_id(connection)
          subscriptions = AppApi.request(:get, '/2/activity/subscriptions')['data'] || []

          subscriptions
            .find { |sub| sub['event_type'] == 'post.create' && sub.dig('filter', 'user_id') == connection.x_user_id.to_s }
            &.dig('subscription_id')
        rescue Client::ApiError => e
          Rails.logger.warn("[EPSILON X] Subscription lookup for ##{connection.id}: #{e.message}")
          nil
        end

        def forget_subscription!(connection)
          connection.update!(x_subscription_id: nil, webhook_subscribed_at: nil)
          true
        end
      end
    end
  end
end
