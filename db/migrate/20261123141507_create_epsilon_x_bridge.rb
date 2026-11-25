# frozen_string_literal: true

class CreateEpsilonXBridge < ActiveRecord::Migration[8.1]
  def change
    create_table :epsilon_x_connections do |t|
      t.references :account, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.bigint :x_user_id, null: false, index: { unique: true }
      t.string :x_username, null: false, default: ''
      t.text :access_token
      t.text :refresh_token
      t.datetime :token_expires_at
      t.boolean :send_enabled, null: false, default: false
      t.boolean :receive_enabled, null: false, default: false
      t.integer :send_daily_cap, null: false, default: 10
      t.integer :receive_daily_cap, null: false, default: 10
      t.bigint :last_received_tweet_id
      t.integer :status, null: false, default: 0
      t.text :last_error
      # X profile facts refreshed weekly via users/me (premium => 25k chars,
      # no truncation; username refresh also covers handle renames).
      t.string :x_verified_type, null: false, default: ''
      # Protected X account => imports become followers-only on Epsilon
      # (importing a protected timeline as public posts would be a leak).
      t.boolean :x_protected, null: false, default: false
      t.datetime :x_checked_at

      t.timestamps
    end

    create_table :epsilon_x_post_links do |t|
      t.references :epsilon_x_connection, null: false, index: true, foreign_key: { on_delete: :cascade }
      t.integer :direction, null: false
      # Nullified (not cascaded) on status deletion: the row must outlive the
      # local status so an already-sent tweet can never be re-imported.
      t.references :status, index: false, foreign_key: { on_delete: :nullify }
      t.bigint :tweet_id, null: false

      t.timestamps
    end

    add_index :epsilon_x_post_links, [:direction, :tweet_id], unique: true
    add_index :epsilon_x_post_links, [:direction, :status_id], unique: true, where: 'status_id IS NOT NULL'
  end
end
