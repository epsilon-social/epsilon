# frozen_string_literal: true

class CreateEpsilonXSettings < ActiveRecord::Migration[8.1]
  def change
    # Key-value settings of the X bridge (same pattern as
    # epsilon_review_settings). First use: the global daily ops circuit
    # breaker, admin-tunable — it must grow with the user base without a
    # redeploy. Chapter 3 will add more (per-plan caps, frequencies…).
    create_table :epsilon_x_settings do |t|
      t.string :key, null: false
      t.text :value

      t.timestamps
    end

    add_index :epsilon_x_settings, :key, unique: true
  end
end
