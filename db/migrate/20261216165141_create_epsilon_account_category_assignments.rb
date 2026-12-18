# frozen_string_literal: true

class CreateEpsilonAccountCategoryAssignments < ActiveRecord::Migration[8.1]
  def up
    create_table :epsilon_account_category_assignments do |t|
      t.references :account, null: false, index: false, foreign_key: { on_delete: :cascade }
      # Explicit index names: the auto-generated ones would exceed PostgreSQL's
      # 63-character identifier limit.
      t.references :category_master, null: false, foreign_key: true, index: { name: 'idx_epsilon_account_category_assignments_category' }
      t.timestamps
    end

    add_index :epsilon_account_category_assignments,
              [:account_id, :category_master_id],
              unique: true,
              name: 'idx_unique_epsilon_account_category_assignments'

    # Copy the legacy one-category-per-account whitelist. The legacy table has
    # no foreign key on account_id, so the JOIN drops potential orphans, and
    # category_master_id used to be nullable, hence the NOT NULL filter.
    # The table holds a handful of admin-curated rows: the copy is instant.
    safety_assured do
      execute <<~SQL.squish
        INSERT INTO epsilon_account_category_assignments (account_id, category_master_id, created_at, updated_at)
        SELECT o.account_id, o.category_master_id, o.created_at, o.updated_at
        FROM account_category_overrides o
        JOIN accounts a ON a.id = o.account_id
        WHERE o.category_master_id IS NOT NULL
      SQL
    end
  end

  def down
    drop_table :epsilon_account_category_assignments
  end
end
