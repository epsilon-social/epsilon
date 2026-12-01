# frozen_string_literal: true

# == Schema Information
#
# Table name: epsilon_x_settings
#
#  id         :bigint(8)        not null, primary key
#  key        :string           not null
#  value      :text
#  created_at :datetime         not null
#  updated_at :datetime         not null
#
module Epsilon
  class XSetting < ApplicationRecord
    self.table_name = 'epsilon_x_settings'

    validates :key, presence: true, uniqueness: true

    GLOBAL_CAP_KEY     = 'global_daily_ops_cap'
    GLOBAL_CAP_DEFAULT = 100
    GLOBAL_CAP_RANGE   = (1..1_000_000)
    CACHE_TTL          = 1.minute

    # XAA webhook registration (managed by the epsilon:x:webhook rake tasks).
    WEBHOOK_ID_KEY  = 'x_webhook_id'
    WEBHOOK_URL_KEY = 'x_webhook_url'

    # Read on every billed operation: cached briefly so the circuit breaker
    # costs one query per minute, not one per tweet.
    def self.global_daily_ops_cap
      Rails.cache.fetch("epsilon:x:setting:#{GLOBAL_CAP_KEY}", expires_in: CACHE_TTL) do
        stored = find_by(key: GLOBAL_CAP_KEY)&.value
        fallback = ENV.fetch('EPSILON_X_DAILY_OPS_CAP', GLOBAL_CAP_DEFAULT)

        (stored.presence || fallback).to_i
      end
    end

    # Plain key-value accessors for low-frequency settings (webhook id/url):
    # read on management paths only, no caching needed.
    def self.value_for(key)
      find_by(key: key)&.value
    end

    def self.put!(key, value)
      find_or_initialize_by(key: key).update!(value: value.to_s)
    end

    def self.forget!(key)
      find_by(key: key)&.destroy!
    end

    def self.update_global_daily_ops_cap!(value)
      cap = value.to_i
      raise ArgumentError, "cap out of range: #{value}" unless GLOBAL_CAP_RANGE.cover?(cap)

      find_or_initialize_by(key: GLOBAL_CAP_KEY).update!(value: cap.to_s)
      Rails.cache.delete("epsilon:x:setting:#{GLOBAL_CAP_KEY}")

      cap
    end
  end
end
