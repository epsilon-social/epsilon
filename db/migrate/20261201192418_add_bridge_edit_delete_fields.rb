# frozen_string_literal: true

class AddBridgeEditDeleteFields < ActiveRecord::Migration[8.1]
  def change
    # LinkedIn poll posts can never be edited (API rule): flagged at send
    # time so the edit propagation skips them without a remote read.
    add_column :epsilon_linkedin_post_links, :poll, :boolean, default: false, null: false

    # Mirrored deletions on X are billed ($0.01): ledger field.
    add_column :epsilon_x_operation_rollups, :deletes, :integer, default: 0, null: false
  end
end
