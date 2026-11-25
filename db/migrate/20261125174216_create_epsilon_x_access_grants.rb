# frozen_string_literal: true

class CreateEpsilonXAccessGrants < ActiveRecord::Migration[8.1]
  def change
    # Chapter-2 beta gate, admin-managed (replaces the env allowlist): who may
    # link an X account. The grant exists independently of the connection —
    # access is given before anything is linked.
    create_table :epsilon_x_access_grants do |t|
      t.references :account, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.references :granted_by_account, index: false, foreign_key: { to_table: :accounts, on_delete: :nullify }

      t.timestamps
    end
  end
end
