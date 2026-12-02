# frozen_string_literal: true

# == Schema Information
#
# Table name: epsilon_linkedin_connections
#
#  id                 :bigint(8)        not null, primary key
#  accepted_origins   :jsonb            not null
#  access_token       :text
#  last_error         :text
#  linkedin_name      :string           default(""), not null
#  send_daily_cap     :integer          default(10), not null
#  send_enabled       :boolean          default(FALSE), not null
#  status             :integer          default("active"), not null
#  token_expires_at   :datetime
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  account_id         :bigint(8)        not null
#  linkedin_member_id :string           not null
#
module Epsilon
  class LinkedinConnection < ApplicationRecord
    self.table_name = 'epsilon_linkedin_connections'

    encrypts :access_token

    belongs_to :account
    has_many :post_links, class_name: 'Epsilon::LinkedinPostLink', foreign_key: :epsilon_linkedin_connection_id, inverse_of: :connection, dependent: :destroy

    enum :status, { active: 0, revoked: 1, error: 2 }, prefix: true

    validates :linkedin_member_id, presence: true, uniqueness: true
    validates :send_daily_cap, numericality: { only_integer: true, in: 0..1000 }

    scope :sendable, -> { status_active.where(send_enabled: true).joins(:account).merge(Account.without_suspended) }
    scope :sendable_for, ->(account_id) { sendable.where(account_id: account_id) }

    def member_urn
      "urn:li:person:#{linkedin_member_id}"
    end

    # LinkedIn access tokens last ~60 days and self-serve apps get no refresh
    # token: an expired token means the user must re-link.
    def token_expired?
      token_expires_at.present? && token_expires_at.past?
    end

    def client
      Epsilon::Linkedin::Client.new(access_token)
    end

    def mark_error!(message)
      update!(status: :error, last_error: message.to_s.truncate(500))
    end

    # Routing matrix: which post origins this destination propagates
    # ('native', 'x', 'youtube' — never 'linkedin', anti-loop).
    def accepts_origin?(origin)
      Array(accepted_origins).include?(origin.to_s)
    end
  end
end
