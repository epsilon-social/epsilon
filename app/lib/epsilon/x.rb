# frozen_string_literal: true

module Epsilon
  module X
    # Global kill-switch, same philosophy as the AI moderation one: flip the
    # env var and restart to silence the whole bridge (both directions).
    def self.enabled?
      ENV['EPSILON_X_BRIDGE_ENABLED'] == 'true'
    end
  end
end
