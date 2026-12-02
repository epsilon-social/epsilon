# frozen_string_literal: true

# == Schema Information
#
# Table name: epsilon_x_connections
#
#  id                     :bigint(8)        not null, primary key
#  accepted_origins       :jsonb            not null
#  access_token           :text
#  last_error             :text
#  receive_daily_cap      :integer          default(10), not null
#  receive_enabled        :boolean          default(FALSE), not null
#  refresh_token          :text
#  send_daily_cap         :integer          default(10), not null
#  send_enabled           :boolean          default(FALSE), not null
#  status                 :integer          default("active"), not null
#  token_expires_at       :datetime
#  webhook_subscribed_at  :datetime
#  x_checked_at           :datetime
#  x_protected            :boolean          default(FALSE), not null
#  x_username             :string           default(""), not null
#  x_verified_type        :string           default(""), not null
#  created_at             :datetime         not null
#  updated_at             :datetime         not null
#  account_id             :bigint(8)        not null
#  last_received_tweet_id :bigint(8)
#  x_subscription_id      :string
#  x_user_id              :bigint(8)        not null
#
module Epsilon
  class XConnection < ApplicationRecord
    self.table_name = 'epsilon_x_connections'

    encrypts :access_token, :refresh_token

    belongs_to :account
    has_many :post_links, class_name: 'Epsilon::XPostLink', foreign_key: :epsilon_x_connection_id, inverse_of: :connection, dependent: :destroy

    enum :status, { active: 0, revoked: 1, error: 2 }, prefix: true

    validates :x_user_id, presence: true, uniqueness: true
    validates :send_daily_cap, :receive_daily_cap, numericality: { only_integer: true, in: 0..1000 }

    # Suspended (banned) accounts are excluded from both directions: sending
    # is naturally dead (they cannot post), but without this guard the
    # receive poller would keep paying reads and attempting imports for them.
    scope :sendable, -> { status_active.where(send_enabled: true).joins(:account).merge(Account.without_suspended) }
    scope :receivable, -> { status_active.where(receive_enabled: true).joins(:account).merge(Account.without_suspended) }
    scope :sendable_for, ->(account_id) { sendable.where(account_id: account_id) }

    # Chapter 2+: per-user OAuth 2.0 tokens stored encrypted on the row,
    # refreshed lazily (X access tokens live 2 h). Chapter-1 POC fallback:
    # a connection without stored tokens authenticates with the static
    # OAuth 1.0a env keys.
    def oauth2?
      access_token.present?
    end

    def client
      if oauth2?
        Epsilon::X::Client.new(bearer: Epsilon::X::TokenRefresher.new(self).fresh_token!)
      else
        Epsilon::X::Client.new(oauth1_credentials)
      end
    end

    def oauth1_credentials
      {
        consumer_key: ENV.fetch('EPSILON_X_TEST_API_KEY'),
        consumer_secret: ENV.fetch('EPSILON_X_TEST_API_SECRET'),
        token: ENV.fetch('EPSILON_X_TEST_ACCESS_TOKEN'),
        token_secret: ENV.fetch('EPSILON_X_TEST_ACCESS_SECRET'),
      }
    end

    # X Premium ('blue') and Verified Organizations ('business') accounts can
    # post up to 25 000 characters — comfortably above Epsilon's 9 000 limit,
    # so their crossposts are never truncated.
    PREMIUM_VERIFIED_TYPES = %w(blue business).freeze

    def premium?
      PREMIUM_VERIFIED_TYPES.include?(x_verified_type)
    end

    def profile_stale?
      x_checked_at.nil? || x_checked_at < 7.days.ago
    end

    # Refreshes username (handle renames) and verified_type (premium status)
    # from a users/me payload.
    def refresh_profile!(me_payload)
      update!(
        x_username: me_payload.dig('data', 'username') || x_username,
        x_verified_type: me_payload.dig('data', 'verified_type').to_s,
        x_protected: me_payload.dig('data', 'protected') == true,
        x_checked_at: Time.current
      )
    end

    # Visibility of imported posts: a protected X timeline must not become
    # public on Epsilon.
    def import_visibility
      x_protected? ? 'private' : 'public'
    end

    def mark_error!(message)
      update!(status: :error, last_error: message.to_s.truncate(500))
    end

    # Routing matrix: which post origins this destination propagates
    # ('native', 'linkedin', 'youtube' — never 'x', anti-loop).
    def accepts_origin?(origin)
      Array(accepted_origins).include?(origin.to_s)
    end
  end
end
