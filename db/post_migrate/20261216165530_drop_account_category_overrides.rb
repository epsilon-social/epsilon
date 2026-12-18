# frozen_string_literal: true

class DropAccountCategoryOverrides < ActiveRecord::Migration[8.1]
  def up
    # Superseded by epsilon_account_category_assignments (N categories per
    # account), populated by the companion pre-deployment migration. Post-deploy
    # only: by then no running code references this table anymore.
    safety_assured { drop_table :account_category_overrides }
  end

  def down
    create_table :account_category_overrides, id: false do |t|
      t.bigint :account_id, primary_key: true
      t.references :category_master, foreign_key: true
      t.timestamps
    end

    # Lossy by design: the legacy table holds a single category per account,
    # so only the oldest assignment of each account is kept.
    safety_assured do
      execute <<~SQL.squish
        INSERT INTO account_category_overrides (account_id, category_master_id, created_at, updated_at)
        SELECT DISTINCT ON (account_id) account_id, category_master_id, created_at, updated_at
        FROM epsilon_account_category_assignments
        ORDER BY account_id, created_at
      SQL
    end
  end
end
