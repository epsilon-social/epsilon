# frozen_string_literal: true

module Epsilon
  # Flow states of the routing-matrix ribbons (settings "Propagations").
  # One ribbon per origin→destination flow; a ribbon is binary:
  # 'on', 'off', or 'none' (platform not linked / coming soon).
  module BridgeFlowsHelper
    # Ordered list of every ribbon with its computed state.
    def epsilon_bridge_flows(connection, linkedin, youtube = nil)
      x_in    = connection&.status_active? && connection.receive_enabled
      x_out   = connection&.status_active? && connection.send_enabled
      li_out  = linkedin&.status_active? && linkedin.send_enabled
      yt_in   = youtube&.status_active?

      [
        { id: 'x_to_epsilon',        origin: 'x',       state: flow_state(connection, x_in) },
        { id: 'youtube_to_epsilon',  origin: 'youtube', state: flow_state(youtube, yt_in) },
        { id: 'epsilon_to_x',        origin: 'native',  state: flow_state(connection, x_out && connection&.accepts_origin?('native')) },
        { id: 'epsilon_to_linkedin', origin: 'native',  state: flow_state(linkedin, li_out && linkedin&.accepts_origin?('native')) },
        { id: 'x_to_linkedin',       origin: 'x',       state: transit_state(connection, linkedin, x_in && li_out && linkedin&.accepts_origin?('x')) },
        { id: 'youtube_to_x',        origin: 'youtube', state: transit_state(youtube, connection, yt_in && x_out && connection&.accepts_origin?('youtube')) },
        { id: 'youtube_to_linkedin', origin: 'youtube', state: transit_state(youtube, linkedin, yt_in && li_out && linkedin&.accepts_origin?('youtube')) },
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
