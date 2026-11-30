# frozen_string_literal: true

class CreateEpsilonXOperationRollups < ActiveRecord::Migration[8.1]
  def change
    # Persistent daily ledger of billed X operations per connection — the
    # Redis counters expire after 48h and cannot feed any history/graph.
    # Volumes only, by operation type: costs are COMPUTED from current
    # tariffs at display time (X prices change; stored amounts would rot).
    create_table :epsilon_x_operation_rollups do |t|
      t.references :epsilon_x_connection, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.date :day, null: false
      t.integer :sent_plain, null: false, default: 0
      t.integer :sent_with_link, null: false, default: 0
      t.integer :received, null: false, default: 0
      t.integer :profile_reads, null: false, default: 0

      t.timestamps
    end

    add_index :epsilon_x_operation_rollups, [:epsilon_x_connection_id, :day], unique: true, name: 'index_epsilon_x_operation_rollups_on_connection_and_day'
    add_index :epsilon_x_operation_rollups, :day
  end
end
