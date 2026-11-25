# frozen_string_literal: true

# == Schema Information
#
# Table name: epsilon_x_access_grants
#
#  id                    :bigint(8)        not null, primary key
#  created_at            :datetime         not null
#  updated_at            :datetime         not null
#  account_id            :bigint(8)        not null
#  granted_by_account_id :bigint(8)
#
module Epsilon
  class XAccessGrant < ApplicationRecord
    self.table_name = 'epsilon_x_access_grants'

    belongs_to :account
    belongs_to :granted_by_account, class_name: 'Account', optional: true

    validates :account_id, uniqueness: true
  end
end
