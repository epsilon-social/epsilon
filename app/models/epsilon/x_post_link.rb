# frozen_string_literal: true

# == Schema Information
#
# Table name: epsilon_x_post_links
#
#  id                      :bigint(8)        not null, primary key
#  direction               :integer          not null
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  epsilon_x_connection_id :bigint(8)        not null
#  status_id               :bigint(8)
#  tweet_id                :bigint(8)        not null
#
# Canonical cross-platform identity of a bridged post: the stored pair
# (status_id, tweet_id) with its direction. Both pipelines consult it before
# acting, which is what breaks the send->receive->send loop, and the unique
# indexes make either pipeline idempotent under job retries.
module Epsilon
  class XPostLink < ApplicationRecord
    self.table_name = 'epsilon_x_post_links'

    belongs_to :connection, class_name: 'Epsilon::XConnection', foreign_key: :epsilon_x_connection_id, inverse_of: :post_links
    belongs_to :status, optional: true

    enum :direction, { sent: 0, received: 1 }, prefix: true

    validates :tweet_id, presence: true, uniqueness: { scope: :direction }
    validates :status_id, uniqueness: { scope: :direction }, allow_nil: true
  end
end
