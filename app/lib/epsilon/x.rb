# frozen_string_literal: true

module Epsilon
  module X
    # Global kill-switch, same philosophy as the AI moderation one: flip the
    # env var and restart to silence the whole bridge (both directions).
    def self.enabled?
      ENV['EPSILON_X_BRIDGE_ENABLED'] == 'true'
    end

    # Chapter-2 beta gate: linking is open only to allowlisted usernames
    # (every connection costs real money). Replaced by paid plans in ch. 3.
    def self.allowed_account?(account)
      return false if account.nil?

      ENV.fetch('EPSILON_X_ALLOWED_USERNAMES', '')
        .split(',')
        .map { |username| username.strip.downcase }
        .include?(account.username.downcase)
    end
  end
end
