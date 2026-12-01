# frozen_string_literal: true

class CreateBridgeGrantsAndLinkedinRollups < ActiveRecord::Migration[8.1]
  def change
    # The grant has always been de facto bridge-wide (one grant opens every
    # bridge): the name now says it. Renaming is still free — the bridge
    # has never shipped to production (dev/preprod only), which is exactly
    # why safety_assured is legitimate here.
    safety_assured { rename_table :epsilon_x_access_grants, :epsilon_bridge_access_grants }

    # Unified product quota (decision 01/12/2026): ONE daily cap per
    # account, counted once per post across all bridges. Lives on the
    # grant — per-bridge connection caps stop driving quotas (kept as
    # columns for potential bridge-specific overrides later).
    add_column :epsilon_bridge_access_grants, :send_daily_cap, :integer, default: 10, null: false
    add_column :epsilon_bridge_access_grants, :receive_daily_cap, :integer, default: 10, null: false

    # LinkedIn ledger: the API is free but volumes are monitored (bursts,
    # anomalies) and feed the bridges dashboard alongside X costs.
    create_table :epsilon_linkedin_operation_rollups do |t|
      t.references :epsilon_linkedin_connection, null: false, foreign_key: { to_table: :epsilon_linkedin_connections }, index: false
      t.date :day, null: false
      t.integer :sent, default: 0, null: false
      t.integer :edits, default: 0, null: false
      t.integer :deletes, default: 0, null: false
      t.timestamps

      t.index [:epsilon_linkedin_connection_id, :day], unique: true, name: 'idx_epsilon_linkedin_rollups_connection_day'
    end
  end
end
