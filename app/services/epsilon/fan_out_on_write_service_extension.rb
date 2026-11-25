# frozen_string_literal: true

module Epsilon
  module FanOutOnWriteServiceExtension
    extend ActiveSupport::Concern

    def call(status, **options)
      return if status.respond_to?(:pending_ai?) && status.pending_ai?

      super.tap { epsilon_x_crosspost!(status, options) }
    end

    private

    # X bridge send hook. Anchored here on purpose: fan-out only runs for
    # statuses that actually go out to feeds, so a pending_ai status can only
    # be crossposted once approved (including reaper releases) — no moderation
    # logic is duplicated. Edits (update: true) are not re-sent.
    def epsilon_x_crosspost!(status, options)
      return unless Epsilon::X.enabled?
      return if options[:update]
      return unless status.local? && status.public_visibility? && !status.reblog?
      return unless Epsilon::XConnection.sendable_for(status.account_id).exists?

      Epsilon::X::SendWorker.perform_async(status.id)
    rescue => e
      # The bridge must never break feed delivery.
      Rails.logger.error("[EPSILON X] Failed to enqueue crosspost for ##{status.id}: #{e.class} #{e.message}")
    end
  end
end
