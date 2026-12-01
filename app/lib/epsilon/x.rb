# frozen_string_literal: true

module Epsilon
  module X
    # Global kill-switch, same philosophy as the AI moderation one: flip the
    # env var and restart to silence the whole bridge (both directions).
    def self.enabled?
      ENV['EPSILON_X_BRIDGE_ENABLED'] == 'true'
    end

    # Chapter-2 beta gate: linking is open only to accounts holding an
    # admin-managed access grant (every connection costs real money).
    # Replaced by paid plans in chapter 3.
    #
    # Guarded by enabled? so the kill-switch silences the WHOLE bridge
    # (workers, settings UI, OAuth flow) — and so an instance that has not
    # configured/migrated the bridge yet never even queries its tables
    # (the navigation calls this on every settings page render).
    def self.allowed_account?(account)
      return false unless enabled?
      return false if account.nil?

      ::Epsilon::BridgeAccessGrant.exists?(account_id: account.id)
    end
  end
end
