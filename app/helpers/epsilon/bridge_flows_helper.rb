# frozen_string_literal: true

module Epsilon
  # Flow states of the routing-matrix ribbons (settings "Propagations").
  # One ribbon per origin→destination flow; a ribbon is binary:
  # 'on', 'off', or 'none' (platform not linked / coming soon).
  module BridgeFlowsHelper
    # Ordered list of every ribbon with its computed state. Instagram and
    # YouTube are announced platforms: every ribbon touching them is 'none'.
    def epsilon_bridge_flows(connection, linkedin)
      x_in   = connection&.status_active? && connection.receive_enabled
      x_out  = connection&.status_active? && connection.send_enabled
      li_out = linkedin&.status_active? && linkedin.send_enabled

      [
        { id: 'x_to_epsilon',          origin: 'x',         state: flow_state(connection, x_in) },
        { id: 'epsilon_to_x',          origin: 'native',    state: flow_state(connection, x_out && connection&.accepts_origin?('native')) },
        { id: 'epsilon_to_linkedin',   origin: 'native',    state: flow_state(linkedin, li_out && linkedin&.accepts_origin?('native')) },
        { id: 'x_to_linkedin',         origin: 'x',         state: transit_state(connection, linkedin, x_in && li_out && linkedin&.accepts_origin?('x')) },
        { id: 'epsilon_to_instagram',  origin: 'native',    state: 'none' },
        { id: 'x_to_instagram',        origin: 'x',         state: 'none' },
        { id: 'youtube_to_epsilon',    origin: 'youtube',   state: 'none' },
        { id: 'youtube_to_x',          origin: 'youtube',   state: 'none' },
        { id: 'youtube_to_linkedin',   origin: 'youtube',   state: 'none' },
        { id: 'youtube_to_instagram',  origin: 'youtube',   state: 'none' },
        { id: 'instagram_to_epsilon',  origin: 'instagram', state: 'none' },
        { id: 'instagram_to_x',        origin: 'instagram', state: 'none' },
        { id: 'instagram_to_linkedin', origin: 'instagram', state: 'none' },
      ]
    end

    private

    def flow_state(conn, active)
      return 'none' if conn.nil?

      active ? 'on' : 'off'
    end

    # A transit ribbon needs BOTH ends linked.
    def transit_state(source, destination, active)
      return 'none' if source.nil? || destination.nil?

      active ? 'on' : 'off'
    end
  end
end
