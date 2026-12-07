# frozen_string_literal: true

# == Schema Information
#
# Table name: epsilon_youtube_operation_rollups
#
#  id                            :bigint(8)        not null, primary key
#  day                           :date             not null
#  received                      :integer          default(0), not null
#  created_at                    :datetime         not null
#  updated_at                    :datetime         not null
#  epsilon_youtube_connection_id :bigint(8)
#
module Epsilon
  # YouTube is free (WebSub, no API quota) but imported volumes are
  # monitored like the LinkedIn ledger: anomalies show on the bridges
  # dashboard. Rows outlive their connection (nullify on unlink).
  class YoutubeOperationRollup < ApplicationRecord
    self.table_name = 'epsilon_youtube_operation_rollups'

    FIELDS = %i(received).freeze

    belongs_to :connection, class_name: 'Epsilon::YoutubeConnection', foreign_key: :epsilon_youtube_connection_id, inverse_of: false, optional: true

    validates :day, presence: true, uniqueness: { scope: :epsilon_youtube_connection_id }

    scope :for_month, ->(date) { where(day: date.all_month) }

    def self.track!(connection_id, field = :received, amount = 1)
      raise ArgumentError, "unknown operation #{field}" unless FIELDS.include?(field)

      upsert(
        { :epsilon_youtube_connection_id => connection_id, :day => Time.zone.today, field => amount },
        unique_by: [:epsilon_youtube_connection_id, :day],
        on_duplicate: Arel.sql("#{field} = epsilon_youtube_operation_rollups.#{field} + #{amount.to_i}, updated_at = NOW()")
      )
    end
  end
end
