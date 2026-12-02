# frozen_string_literal: true

class AddAcceptedOriginsToBridgeConnections < ActiveRecord::Migration[8.1]
  def change
    # Routing matrix (decision 02/12): each DESTINATION lists the post
    # origins it propagates. Defaults reproduce the hub behaviour (every
    # origin except itself), so deploying changes nothing until a user
    # opts out of a flow.
    add_column :epsilon_x_connections, :accepted_origins, :jsonb, null: false, default: %w(native linkedin youtube)
    add_column :epsilon_linkedin_connections, :accepted_origins, :jsonb, null: false, default: %w(native x youtube)
  end
end
