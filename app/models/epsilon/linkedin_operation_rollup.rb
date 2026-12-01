# frozen_string_literal: true

# == Schema Information
#
# Table name: epsilon_linkedin_operation_rollups
#
#  id                             :bigint(8)        not null, primary key
#  day                            :date             not null
#  deletes                        :integer          default(0), not null
#  edits                          :integer          default(0), not null
#  sent                           :integer          default(0), not null
#  created_at                     :datetime         not null
#  updated_at                     :datetime         not null
#  epsilon_linkedin_connection_id :bigint(8)
#
module Epsilon
  # LinkedIn twin of XOperationRollup — everything costs $0 (free API) but
  # volumes are monitored: bursts and anomalies show on the bridges
  # dashboard next to the X costs.
  class LinkedinOperationRollup < ApplicationRecord
    self.table_name = 'epsilon_linkedin_operation_rollups'

    FIELDS = %i(sent edits deletes).freeze

    # optional: rows outlive their connection (nullified on unlink) so the
    # monitored volumes keep their history.
    belongs_to :connection, class_name: 'Epsilon::LinkedinConnection', foreign_key: :epsilon_linkedin_connection_id, inverse_of: false, optional: true

    validates :day, presence: true, uniqueness: { scope: :epsilon_linkedin_connection_id }

    scope :for_month, ->(date) { where(day: date.all_month) }

    # Atomic daily upsert: workers call this concurrently.
    def self.track!(connection_id, field, amount = 1)
      raise ArgumentError, "unknown operation #{field}" unless FIELDS.include?(field)

      upsert(
        { :epsilon_linkedin_connection_id => connection_id, :day => Time.zone.today, field => amount },
        unique_by: [:epsilon_linkedin_connection_id, :day],
        on_duplicate: Arel.sql("#{field} = epsilon_linkedin_operation_rollups.#{field} + #{amount.to_i}, updated_at = NOW()")
      )
    end
  end
end
