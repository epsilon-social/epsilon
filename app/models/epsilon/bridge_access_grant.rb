# frozen_string_literal: true

# == Schema Information
#
# Table name: epsilon_bridge_access_grants
#
#  id                    :bigint(8)        not null, primary key
#  receive_daily_cap     :integer          default(10), not null
#  send_daily_cap        :integer          default(10), not null
#  created_at            :datetime         not null
#  updated_at            :datetime         not null
#  account_id            :bigint(8)        not null
#  granted_by_account_id :bigint(8)
#
module Epsilon
  # Admin-managed access to the bridges (beta gate): ONE grant opens every
  # bridge Epsilon offers (X, LinkedIn, …). Also carries the unified product
  # quotas — "N posts relayed/imported per day", counted once per post
  # whatever the number of destinations.
  class BridgeAccessGrant < ApplicationRecord
    self.table_name = 'epsilon_bridge_access_grants'

    belongs_to :account
    belongs_to :granted_by_account, class_name: 'Account', optional: true

    validates :account_id, uniqueness: true
    validates :send_daily_cap, :receive_daily_cap, numericality: { only_integer: true, in: 0..1000 }
  end
end
