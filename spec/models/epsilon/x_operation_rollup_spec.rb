# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::XOperationRollup do
  let(:connection) { Fabricate('Epsilon::XConnection') }

  describe '.track!' do
    it 'creates then increments the daily row atomically per type' do
      described_class.track!(connection.id, :sent_plain)
      described_class.track!(connection.id, :sent_plain, 2)
      described_class.track!(connection.id, :received, 5)

      rollup = described_class.find_by(epsilon_x_connection_id: connection.id, day: Time.zone.today)
      expect(rollup.sent_plain).to eq 3
      expect(rollup.received).to eq 5
      expect(rollup.sent_with_link).to eq 0
    end

    it 'rejects unknown operation types' do
      expect { described_class.track!(connection.id, :free_lunch) }.to raise_error(ArgumentError)
    end
  end

  describe '#cost_usd' do
    it 'computes the bill from current tariffs' do
      rollup = described_class.create!(connection: connection, day: Time.zone.today, sent_plain: 10, sent_with_link: 2, received: 20, profile_reads: 1)

      expect(rollup.cost_usd).to be_within(0.0001).of((10 * 0.015) + (2 * 0.20) + (20 * 0.005) + (1 * 0.01))
    end
  end

  describe 'ledger persistence across unlink' do
    it 'keeps the rows (nullified) when the connection is destroyed' do
      connection = Fabricate('Epsilon::XConnection')
      described_class.track!(connection.id, :sent_plain)

      connection.destroy!

      rollup = described_class.find_by(day: Time.zone.today)
      expect(rollup).to be_present
      expect(rollup.epsilon_x_connection_id).to be_nil
      expect(rollup.sent_plain).to eq 1
    end
  end
end
