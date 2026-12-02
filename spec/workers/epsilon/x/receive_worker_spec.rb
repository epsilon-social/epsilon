# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::X::ReceiveWorker do
  subject(:worker) { described_class.new }

  let(:account) { Fabricate(:account) }
  let(:client)  { instance_double(Epsilon::X::Client) }
  let(:connection) do
    Fabricate(
      'Epsilon::XConnection',
      account: account,
      x_user_id: 9_555_666,
      x_checked_at: Time.current,
      last_received_tweet_id: 100
    )
  end
  let(:relation) { instance_double(ActiveRecord::Relation, find_by: connection) }

  before do
    Fabricate('Epsilon::BridgeAccessGrant', account: account)
    allow(Epsilon::X).to receive(:enabled?).and_return(true)
    allow(Epsilon::XConnection).to receive(:receivable).and_return(relation)
    allow(connection).to receive(:client).and_return(client)
  end

  def payload(*tweets)
    { 'data' => tweets }
  end

  def tweet(id, text, edit_chain: [id])
    { 'id' => id.to_s, 'text' => text, 'lang' => 'en', 'edit_history_tweet_ids' => edit_chain.map(&:to_s) }
  end

  describe '#perform' do
    it 'anchors the cursor without importing on the first run' do
      connection.update!(last_received_tweet_id: nil)
      allow(client).to receive(:user_tweets).and_return(payload(tweet(500, 'pre-link tweet')))

      expect { worker.perform(connection.id) }.to_not change(Status, :count)
      expect(connection.reload.last_received_tweet_id).to eq 500
    end

    it 'imports a new tweet as a local status with a received link' do
      allow(client).to receive(:user_tweets).and_return(payload(tweet(200, 'Hello from X')))

      expect { worker.perform(connection.id) }.to change(Status, :count).by(1)

      status = Status.last
      expect(status.text).to eq 'Hello from X'
      expect(Epsilon::XPostLink.where(direction: :received, status_id: status.id, tweet_id: 200)).to exist
      expect(connection.reload.last_received_tweet_id).to eq 200
    end

    it 'does not re-import an already-linked tweet version' do
      Fabricate('Epsilon::XPostLink', connection: connection, direction: :received, status: Fabricate(:status, account: account), tweet_id: 200)
      allow(client).to receive(:user_tweets).and_return(payload(tweet(200, 'Hello again')))

      expect { worker.perform(connection.id) }.to_not change(Status, :count)
    end

    it 'propagates an edit of an imported tweet instead of duplicating it' do
      original = Fabricate(:status, account: account, text: 'Original text')
      link     = Fabricate('Epsilon::XPostLink', connection: connection, direction: :received, status: original, tweet_id: 200)
      allow(client).to receive(:user_tweets).and_return(payload(tweet(201, 'Edited from X', edit_chain: [200, 201])))

      expect { worker.perform(connection.id) }.to_not change(Status, :count)

      expect(original.reload.text).to eq 'Edited from X'
      expect(link.reload.tweet_id).to eq 201
      expect(connection.reload.last_received_tweet_id).to eq 201
    end

    it 're-anchors the mapping without touching the status for an edit of a tweet we sent' do
      mine = Fabricate(:status, account: account, text: 'Written on Epsilon')
      link = Fabricate('Epsilon::XPostLink', connection: connection, direction: :sent, status: mine, tweet_id: 300)
      allow(client).to receive(:user_tweets).and_return(payload(tweet(301, 'Edited on X', edit_chain: [300, 301])))

      expect { worker.perform(connection.id) }.to_not change(Status, :count)

      expect(mine.reload.text).to eq 'Written on Epsilon'
      expect(link.reload.tweet_id).to eq 301
    end

    it 'reconciles a manual mirror instead of importing a duplicate' do
      mine = Fabricate(:status, account: account, text: 'Ma super vidéo du jour')
      allow(client).to receive(:user_tweets).and_return(payload(tweet(400, 'Ma super vidéo du jour')))

      expect { worker.perform(connection.id) }.to_not change(Status, :count)

      expect(Epsilon::XPostLink.where(direction: :sent, status_id: mine.id, tweet_id: 400)).to exist
      expect(connection.reload.last_received_tweet_id).to eq 400
    end

    it 'reconciles a TRUNCATED manual mirror by its prefix' do
      long = "Un très long texte #{'x' * 300} qui dépasse largement la limite"
      mine = Fabricate(:status, account: account, text: long)
      truncated = "#{long[0, 200]}… (suite sur Epsilon social)"
      allow(client).to receive(:user_tweets).and_return(payload(tweet(401, truncated)))

      expect { worker.perform(connection.id) }.to_not change(Status, :count)
      expect(Epsilon::XPostLink.where(direction: :sent, status_id: mine.id, tweet_id: 401)).to exist
    end

    it 'still imports a tweet matching nothing recent' do
      Fabricate(:status, account: account, text: 'Vieux texte', created_at: 3.days.ago)
      allow(client).to receive(:user_tweets).and_return(payload(tweet(402, 'Texte totalement nouveau')))

      expect { worker.perform(connection.id) }.to change(Status, :count).by(1)
    end

    it 'does nothing when the bridge is disabled' do
      allow(Epsilon::X).to receive(:enabled?).and_return(false)

      worker.perform(connection.id)

      expect(connection.reload.last_received_tweet_id).to eq 100
    end
  end
end
