# frozen_string_literal: true

class CreateEpsilonLinkedinBridge < ActiveRecord::Migration[8.1]
  def change
    # Twin of the X bridge (deliberate duplication over premature
    # abstraction: OAuth lifecycles, id formats and APIs differ too much).
    # Send-only for now; receive columns will come with the DMA approval.
    create_table :epsilon_linkedin_connections do |t|
      t.references :account, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      # LinkedIn member id (the `sub` from userinfo, used as urn:li:person:<id>)
      t.string :linkedin_member_id, null: false, index: { unique: true }
      t.string :linkedin_name, null: false, default: ''
      t.text :access_token
      t.datetime :token_expires_at
      t.boolean :send_enabled, null: false, default: false
      t.integer :send_daily_cap, null: false, default: 10
      t.integer :status, null: false, default: 0
      t.text :last_error

      t.timestamps
    end

    create_table :epsilon_linkedin_post_links do |t|
      t.references :epsilon_linkedin_connection, null: false, index: { name: 'index_epsilon_linkedin_post_links_on_connection' }, foreign_key: { on_delete: :cascade }
      t.integer :direction, null: false
      t.references :status, index: false, foreign_key: { on_delete: :nullify }
      # LinkedIn ids are URNs (strings), not integers
      t.string :linkedin_post_urn, null: false

      t.timestamps
    end

    add_index :epsilon_linkedin_post_links, [:direction, :linkedin_post_urn], unique: true, name: 'index_epsilon_linkedin_post_links_on_direction_and_urn'
    add_index :epsilon_linkedin_post_links, [:direction, :status_id], unique: true, where: 'status_id IS NOT NULL', name: 'index_epsilon_linkedin_post_links_on_direction_and_status'
  end
end
