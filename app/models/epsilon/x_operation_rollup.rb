# frozen_string_literal: true

# == Schema Information
#
# Table name: epsilon_x_operation_rollups
#
#  id                      :bigint(8)        not null, primary key
#  day                     :date             not null
#  deletes                 :integer          default(0), not null
#  profile_reads           :integer          default(0), not null
#  received                :integer          default(0), not null
#  sent_plain              :integer          default(0), not null
#  sent_with_link          :integer          default(0), not null
#  webhook_events          :integer          default(0), not null
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  epsilon_x_connection_id :bigint(8)
#
module Epsilon
  class XOperationRollup < ApplicationRecord
    self.table_name = 'epsilon_x_operation_rollups'

    # optional: rows outlive their connection (nullified on unlink) — the
    # ledger must keep reconciling against the X invoice after departures.
    belongs_to :connection, class_name: 'Epsilon::XConnection', foreign_key: :epsilon_x_connection_id, inverse_of: false, optional: true

    validates :day, presence: true, uniqueness: { scope: :epsilon_x_connection_id }

    scope :for_month, ->(date) { where(day: date.all_month) }

    # Current X pay-per-use tariffs, in USD cents*10 (milli-dollars would lose
    # the 1.5¢ write). Kept here, next to the volumes, so a tariff change is
    # one constant away — never persisted.
    TARIFFS_USD = {
      sent_plain: 0.015,
      sent_with_link: 0.20,
      received: 0.005,
      profile_reads: 0.01,
      deletes: 0.01,
      # Webhook deliveries: $0 on the actual invoice (verified 01/12/2026,
      # 8 deliveries = $0 billed) while the grid announces $0.005. Counted
      # anyway — if X ever activates billing, the invoice gap will equal
      # webhook_events x 0.005 and the fix is this constant.
      webhook_events: 0.0,
    }.freeze

    def cost_usd
      TARIFFS_USD.sum { |field, tariff| public_send(field) * tariff }
    end

    # Atomic daily upsert: workers call this concurrently.
    def self.track!(connection_id, field, amount = 1)
      raise ArgumentError, "unknown operation #{field}" unless TARIFFS_USD.key?(field)

      upsert(
        { :epsilon_x_connection_id => connection_id, :day => Time.zone.today, field => amount },
        unique_by: [:epsilon_x_connection_id, :day],
        on_duplicate: Arel.sql("#{field} = epsilon_x_operation_rollups.#{field} + #{amount.to_i}, updated_at = NOW()")
      )
    end
  end
end
