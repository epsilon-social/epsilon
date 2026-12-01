# frozen_string_literal: true

module Epsilon
  module Linkedin
    # Kill-switch of the LinkedIn bridge, independent from the X one.
    def self.enabled?
      ENV['EPSILON_LINKEDIN_BRIDGE_ENABLED'] == 'true'
    end

    # Beta gate: one grant opens ALL bridges (the tester program is global,
    # not per-network) — the grants table is shared with the X bridge.
    def self.allowed_account?(account)
      return false unless enabled?
      return false if account.nil?

      ::Epsilon::BridgeAccessGrant.exists?(account_id: account.id)
    end
  end
end
