# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::Youtube::ReceiveWorker do
  subject(:worker) { described_class.new }

  let(:account)     { Fabricate(:account) }
  let!(:connection) { Fabricate('Epsilon::YoutubeConnection', account: account, channel_id: 'UC_abc') }

  before do
    Fabricate('Epsilon::BridgeAccessGrant', account: account)
    allow(Epsilon::Youtube).to receive(:enabled?).and_return(true)
    allow(Epsilon::Bridge).to receive(:dev_muted?).and_return(false)
  end

  describe '#perform' do
    it 'imports a video as a local status (title + watch link) with a received mapping' do
      expect { worker.perform(connection.id, 'VID1', 'Nouvelle vidéo') }.to change(Status, :count).by(1)

      status = Status.last
      expect(status.text).to eq "Nouvelle vidéo\n\nhttps://www.youtube.com/watch?v=VID1"
      expect(Epsilon::YoutubePostLink.where(direction: :received, status_id: status.id, video_id: 'VID1')).to exist
      expect(connection.reload.last_video_id).to eq 'VID1'
    end

    it 'is idempotent on video_id (re-push / poll overlap)' do
      Fabricate('Epsilon::YoutubePostLink', connection: connection, direction: :received, status: Fabricate(:status, account: account), video_id: 'VID1')

      expect { worker.perform(connection.id, 'VID1', 'again') }.to_not change(Status, :count)
    end

    it 'does nothing when the bridge is dev-muted' do
      allow(Epsilon::Bridge).to receive(:dev_muted?).and_return(true)

      expect { worker.perform(connection.id, 'VID1', 'x') }.to_not change(Status, :count)
    end

    it 'imports as origin youtube (so the routing matrix governs onward sends)' do
      worker.perform(connection.id, 'VID2', 'Titre')

      expect(Epsilon::Bridge.origin_of(Status.last)).to eq 'youtube'
    end
  end
end
