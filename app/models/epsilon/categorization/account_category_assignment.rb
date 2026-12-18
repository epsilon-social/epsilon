# frozen_string_literal: true

# == Schema Information
#
# Table name: epsilon_account_category_assignments
#
#  id                 :bigint(8)        not null, primary key
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  account_id         :bigint(8)        not null
#  category_master_id :bigint(8)        not null
#
# Categories an admin pinned on an account: every new post by that account is
# categorized with all of them (source AUTHOR), on top of hashtag scoring.
class Epsilon::Categorization::AccountCategoryAssignment < ApplicationRecord
  self.table_name = 'epsilon_account_category_assignments'

  # Explicit class names: through-associations on Account resolve the source
  # class from the owner's namespace, where a bare CategoryMaster is unknown.
  belongs_to :account, class_name: 'Account'
  belongs_to :category_master, class_name: 'Epsilon::Categorization::CategoryMaster'

  validates :account_id, uniqueness: { scope: :category_master_id }
end
