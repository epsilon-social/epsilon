# frozen_string_literal: true

module Epsilon
  # Visual states of the routing-matrix arrows (settings "Propagations").
  # States: active (solid), partial (dashed, some origin opted out),
  # off (toggle down or broken connection), none (not linked).
  module BridgeFlowsHelper
    def epsilon_flow_in_state(connection)
      return 'none' if connection.nil?

      connection.status_active? && connection.receive_enabled ? 'active' : 'off'
    end

    def epsilon_flow_out_state(connection, origins)
      return 'none' if connection.nil?
      return 'off' unless connection.status_active? && connection.send_enabled

      origins.all? { |origin| connection.accepts_origin?(origin) } ? 'active' : 'partial'
    end

    def epsilon_flow_details?(connection)
      connection&.status_active? && connection.send_enabled
    end
  end
end
