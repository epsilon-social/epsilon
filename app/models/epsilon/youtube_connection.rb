# frozen_string_literal: true

# == Schema Information
#
# Table name: epsilon_youtube_connections
#
#  id               :bigint(8)        not null, primary key
#  accepted_origins :jsonb            not null
#  channel_title    :string           default(""), not null
#  last_error       :text
#  lease_expires_at :datetime
#  status           :integer          default("active"), not null
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  account_id       :bigint(8)        not null
#  channel_id       :string           not null
#  last_video_id    :string
#
module Epsilon
  # A linked YouTube channel (receive-only). Ownership is proven by Google
  # OAuth at link time; the feed then flows through the free WebSub hub, so
  # no access token is ever stored here.
  class YoutubeConnection < ApplicationRecord
    self.table_name = 'epsilon_youtube_connections'

    belongs_to :account
    has_many :post_links, class_name: 'Epsilon::YoutubePostLink', foreign_key: :epsilon_youtube_connection_id, inverse_of: :connection, dependent: :destroy

    enum :status, { active: 0, revoked: 1, error: 2 }, prefix: true

    validates :channel_id, presence: true, uniqueness: true
    validates :account_id, uniqueness: true

    scope :receivable, -> { status_active.joins(:account).merge(Account.without_suspended) }

    # Imported videos never carry a destination origin of their own: a
    # YouTube connection is a SOURCE, it doesn't "accept" origins for
    # sending. accepted_origins is kept for schema symmetry (unused here).
    def mark_error!(message)
      update!(status: :error, last_error: message.to_s.truncate(500))
    end
  end
end
