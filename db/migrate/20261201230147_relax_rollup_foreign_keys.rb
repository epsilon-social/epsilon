# frozen_string_literal: true

class RelaxRollupForeignKeys < ActiveRecord::Migration[8.1]
  def change
    # The ledgers must survive an unlink: monthly totals reconcile against
    # the X invoice (billing_check). Deleting a connection was either
    # blocked outright (LinkedIn FK, RESTRICT => 500 on unlink) or silently
    # erasing cost history (X FK, CASCADE). Orphaned rows keep the totals
    # true; attribution just becomes "unlinked account".
    change_column_null :epsilon_x_operation_rollups, :epsilon_x_connection_id, true
    change_column_null :epsilon_linkedin_operation_rollups, :epsilon_linkedin_connection_id, true

    # Tiny preprod-only tables: instant FK swaps, no production traffic yet.
    safety_assured do
      remove_foreign_key :epsilon_x_operation_rollups, :epsilon_x_connections
      add_foreign_key :epsilon_x_operation_rollups, :epsilon_x_connections, on_delete: :nullify
      remove_foreign_key :epsilon_linkedin_operation_rollups, :epsilon_linkedin_connections
      add_foreign_key :epsilon_linkedin_operation_rollups, :epsilon_linkedin_connections, on_delete: :nullify
    end
  end
end
