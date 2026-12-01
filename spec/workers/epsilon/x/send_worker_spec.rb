# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::X::SendWorker do
  subject(:worker) { described_class.new }

  let(:account)    { Fabricate(:account) }
  let(:status)     { Fabricate(:status, account: account, text: 'Bonjour X') }
  let(:client)     { instance_double(Epsilon::X::Client) }
  let!(:connection) { Fabricate('Epsilon::XConnection', account: account) }

  before do
    Fabricate('Epsilon::BridgeAccessGrant', account: account)
    allow(Epsilon::X).to receive(:enabled?).and_return(true)
    # The worker only calls .first on the relation; stubbing the instance this
    # way avoids both any_instance and the env-backed POC credentials.
    allow(Epsilon::XConnection).to receive(:sendable_for).and_return([connection])
    allow(connection).to receive(:client).and_return(client)
    allow(client).to receive(:create_tweet).and_return({ 'data' => { 'id' => '123456789' } })
  end

  describe '#perform' do
    it 'sends an eligible public status, records the sent link and the daily rollup' do
      worker.perform(status.id)

      expect(client).to have_received(:create_tweet).with(text: 'Bonjour X', media_ids: [], poll: nil)
      expect(Epsilon::XPostLink.where(direction: :sent, status_id: status.id, tweet_id: 123_456_789)).to exist
      expect(Epsilon::XOperationRollup.find_by(epsilon_x_connection_id: connection.id, day: Time.zone.today)).to have_attributes(sent_plain: 1, sent_with_link: 0)
    end

    it 'rolls up link-carrying posts separately (they cost 13x more)' do
      with_link = Fabricate(:status, account: account, text: 'Lire https://example.com/article')

      worker.perform(with_link.id)

      expect(Epsilon::XOperationRollup.find_by(epsilon_x_connection_id: connection.id, day: Time.zone.today)).to have_attributes(sent_plain: 0, sent_with_link: 1)
    end

    it 'does nothing when the bridge is disabled' do
      allow(Epsilon::X).to receive(:enabled?).and_return(false)

      worker.perform(status.id)

      expect(client).to_not have_received(:create_tweet)
    end

    it 'skips non-public statuses' do
      unlisted = Fabricate(:status, account: account, visibility: :unlisted)

      worker.perform(unlisted.id)

      expect(client).to_not have_received(:create_tweet)
    end

    it 'skips replies' do
      reply = Fabricate(:status, account: account, thread: Fabricate(:status))

      worker.perform(reply.id)

      expect(client).to_not have_received(:create_tweet)
    end

    it 'skips boosts (someone else\'s content is never crossposted)' do
      boost = Fabricate(:status, account: account, reblog: Fabricate(:status))

      worker.perform(boost.id)

      expect(client).to_not have_received(:create_tweet)
    end

    it 'skips quote posts (no context on the X side)' do
      quoted = Fabricate(:status)
      quoting = Fabricate(:status, account: account)
      Fabricate(:quote, status: quoting, quoted_status: quoted)

      worker.perform(quoting.id)

      expect(client).to_not have_received(:create_tweet)
    end

    it 'sends convertible polls as REAL X polls' do
      poll = Fabricate(:poll, account: account, options: %w(Oui Non), expires_at: 2.days.from_now)
      with_poll = Fabricate(:status, account: account, text: 'Alors ?', poll: poll)

      worker.perform(with_poll.id)

      expect(client).to have_received(:create_tweet).with(
        text: 'Alors ?',
        media_ids: [],
        poll: hash_including(options: %w(Oui Non))
      )
    end

    it 'falls back to hard text when an option exceeds the 25-char X limit' do
      poll = Fabricate(:poll, account: account, options: ['Oui', 'Une option vraiment beaucoup trop longue pour X'])
      with_poll = Fabricate(:status, account: account, text: 'Alors ?', poll: poll)

      worker.perform(with_poll.id)

      expect(client).to have_received(:create_tweet).with(
        text: a_string_including('Sondage', '· Oui'),
        media_ids: [],
        poll: nil
      )
    end

    it 'skips sensitive/CW statuses' do
      cw = Fabricate(:status, account: account, sensitive: true, spoiler_text: 'cw')

      worker.perform(cw.id)

      expect(client).to_not have_received(:create_tweet)
    end

    it 'never re-sends a status imported from X (anti-loop)' do
      Fabricate('Epsilon::XPostLink', connection: connection, direction: :received, status: status, tweet_id: 42)

      worker.perform(status.id)

      expect(client).to_not have_received(:create_tweet)
    end

    it 'never sends the same status twice (idempotence)' do
      worker.perform(status.id)
      worker.perform(status.id)

      expect(client).to have_received(:create_tweet).once
    end

    it 'stops when the unified daily send quota is reached' do
      quota = Epsilon::Bridge::Quota.new
      10.times { |i| quota.track_sent!(account.id, "other-#{i}") }

      worker.perform(status.id)

      expect(client).to_not have_received(:create_tweet)
    end

    it 'treats a duplicate-content 403 as success (no retry, no link)' do
      allow(client).to receive(:create_tweet).and_raise(Epsilon::X::Client::ApiError.new(403, 'You are not allowed to create a Tweet with duplicate content.'))

      expect { worker.perform(status.id) }.to_not raise_error
    end

    it 'marks the connection as errored on 401' do
      allow(client).to receive(:create_tweet).and_raise(Epsilon::X::Client::ApiError.new(401, 'Unauthorized'))

      worker.perform(status.id)

      expect(connection.reload.status_error?).to be true
    end
  end
end
