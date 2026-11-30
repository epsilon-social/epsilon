# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::Linkedin::SendWorker do
  subject(:worker) { described_class.new }

  let(:account)     { Fabricate(:account) }
  let(:status)      { Fabricate(:status, account: account, text: 'Bonjour LinkedIn') }
  let(:client)      { instance_double(Epsilon::Linkedin::Client) }
  let!(:connection) { Fabricate('Epsilon::LinkedinConnection', account: account, token_expires_at: 30.days.from_now) }

  before do
    allow(Epsilon::Linkedin).to receive(:enabled?).and_return(true)
    allow(Epsilon::LinkedinConnection).to receive(:sendable_for).and_return([connection])
    allow(connection).to receive(:client).and_return(client)
    allow(client).to receive(:create_post).and_return('urn:li:share:12345')
  end

  describe '#perform' do
    it 'publishes an eligible status and records the sent link' do
      worker.perform(status.id)

      expect(client).to have_received(:create_post).with(author_urn: connection.member_urn, text: 'Bonjour LinkedIn')
      expect(Epsilon::LinkedinPostLink.where(direction: :sent, status_id: status.id, linkedin_post_urn: 'urn:li:share:12345')).to exist
    end

    it 'does nothing when the LinkedIn bridge is disabled' do
      allow(Epsilon::Linkedin).to receive(:enabled?).and_return(false)

      worker.perform(status.id)

      expect(client).to_not have_received(:create_post)
    end

    it 'skips replies, boosts and CW statuses' do
      reply = Fabricate(:status, account: account, thread: Fabricate(:status))
      cw    = Fabricate(:status, account: account, sensitive: true, spoiler_text: 'cw')

      worker.perform(reply.id)
      worker.perform(cw.id)

      expect(client).to_not have_received(:create_post)
    end

    it 'never sends the same status twice' do
      worker.perform(status.id)
      worker.perform(status.id)

      expect(client).to have_received(:create_post).once
    end

    it 'disables the connection when the 60-day token has expired (no refresh possible)' do
      connection.update!(token_expires_at: 1.hour.ago)

      worker.perform(status.id)

      expect(client).to_not have_received(:create_post)
      expect(connection.reload.status_error?).to be true
    end

    it 'stops at the daily cap' do
      budget = Epsilon::Linkedin::Budget.new
      connection.send_daily_cap.times { budget.track_sent!(connection) }

      worker.perform(status.id)

      expect(client).to_not have_received(:create_post)
    end

    it 'marks the connection errored on 401/403' do
      allow(client).to receive(:create_post).and_raise(Epsilon::Linkedin::Client::ApiError.new(401, 'expired token'))

      worker.perform(status.id)

      expect(connection.reload.status_error?).to be true
    end
  end
end
