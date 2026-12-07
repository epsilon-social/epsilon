# frozen_string_literal: true

class CreateEpsilonYoutubeBridge < ActiveRecord::Migration[8.1]
  def change
    # Receive-only YouTube bridge. No OAuth token is stored: the Google
    # login only proves channel ownership at link time; the video feed
    # then flows through the free public WebSub hub (no API quota).
    create_table :epsilon_youtube_connections do |t|
      t.references :account, null: false, foreign_key: { to_table: :accounts, on_delete: :cascade }, index: { unique: true }
      t.string :channel_id, null: false
      t.string :channel_title, null: false, default: ''
      t.integer :status, null: false, default: 0
      t.jsonb :accepted_origins, null: false, default: %w(youtube)
      t.string :last_video_id
      t.datetime :lease_expires_at
      t.text :last_error
      t.timestamps

      t.index :channel_id, unique: true
    end

    create_table :epsilon_youtube_post_links do |t|
      t.references :epsilon_youtube_connection, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.integer :direction, null: false, default: 0
      t.bigint :status_id
      t.string :video_id, null: false
      t.timestamps

      t.index :video_id, unique: true
      t.index :status_id
    end

    create_table :epsilon_youtube_operation_rollups do |t|
      t.references :epsilon_youtube_connection, null: true, foreign_key: { on_delete: :nullify }, index: false
      t.date :day, null: false
      t.integer :received, default: 0, null: false
      t.timestamps

      t.index [:epsilon_youtube_connection_id, :day], unique: true, name: 'idx_epsilon_youtube_rollups_connection_day'
    end
  end
end
