# frozen_string_literal: true

module Epsilon
  module FanOutOnWriteServiceExtension
    extend ActiveSupport::Concern

    def call(status, **options)
      return if status.respond_to?(:pending_ai?) && status.pending_ai?

      super.tap { epsilon_bridge_crossposts!(status, options) }
    end

    private

    # Bridge send hooks (X, LinkedIn). Anchored here on purpose: fan-out only
    # runs for statuses that actually go out to feeds, so a pending_ai status
    # can only be crossposted once approved (including reaper releases) — no
    # moderation logic is duplicated. Edits (update: true) are not re-sent.
    def epsilon_bridge_crossposts!(status, options)
      return if options[:update]
      # Followers-only fans out too: LinkedIn bridges it as CONNECTIONS
      # (each send worker applies its own visibility rules beyond this).
      return unless status.local? && !status.reblog?
      return unless status.public_visibility? || status.private_visibility?

      Epsilon::X::SendWorker.perform_async(status.id) if Epsilon::X.enabled? && Epsilon::XConnection.sendable_for(status.account_id).exists?

      Epsilon::Linkedin::SendWorker.perform_async(status.id) if Epsilon::Linkedin.enabled? && Epsilon::LinkedinConnection.sendable_for(status.account_id).exists?
    rescue => e
      # The bridges must never break feed delivery.
      Rails.logger.error("[EPSILON BRIDGE] Failed to enqueue crosspost for ##{status.id}: #{e.class} #{e.message}")
    end
  end
end
