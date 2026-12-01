# frozen_string_literal: true

# == Schema Information
#
# Table name: epsilon_linkedin_post_links
#
#  id                             :bigint(8)        not null, primary key
#  direction                      :integer          not null
#  linkedin_post_urn              :string           not null
#  poll                           :boolean          default(FALSE), not null
#  created_at                     :datetime         not null
#  updated_at                     :datetime         not null
#  epsilon_linkedin_connection_id :bigint(8)        not null
#  status_id                      :bigint(8)
#
module Epsilon
  class LinkedinPostLink < ApplicationRecord
    self.table_name = 'epsilon_linkedin_post_links'

    belongs_to :connection, class_name: 'Epsilon::LinkedinConnection', foreign_key: :epsilon_linkedin_connection_id, inverse_of: :post_links
    belongs_to :status, optional: true

    enum :direction, { sent: 0, received: 1 }, prefix: true

    validates :linkedin_post_urn, presence: true, uniqueness: { scope: :direction }
    validates :status_id, uniqueness: { scope: :direction }, allow_nil: true
  end
end
