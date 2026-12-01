# frozen_string_literal: true

class AddWebhookEventsToEpsilonXOperationRollups < ActiveRecord::Migration[8.1]
  def change
    # Count of XAA webhook deliveries that triggered this connection. Billed
    # at $0 as of 01/12/2026 (verified on invoice) while X's price grid
    # announces $0.005 — tracked so a silent billing activation shows up as
    # a reconciliation gap, and fixing the dashboard is one tariff flip.
    add_column :epsilon_x_operation_rollups, :webhook_events, :integer, default: 0, null: false
  end
end
