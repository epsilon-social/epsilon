# frozen_string_literal: true

module Epsilon
  module Youtube
    # Kill-switch of the YouTube bridge, independent from the others.
    def self.enabled?
      ENV['EPSILON_YOUTUBE_BRIDGE_ENABLED'] == 'true'
    end

    # Beta gate: one grant opens ALL bridges (shared grants table).
    def self.allowed_account?(account)
      return false unless enabled?
      return false if account.nil?

      ::Epsilon::BridgeAccessGrant.exists?(account_id: account.id)
    end
  end
end
