# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::X::VideoSendWorker do
  subject(:worker) { described_class.new }

  let(:account)     { Fabricate(:account) }
  let(:client)      { instance_double(Epsilon::X::Client) }
  let!(:connection) { Fabricate('Epsilon::XConnection', account: account) }
  let(:mail)        { instance_double(ActionMailer::MessageDelivery, deliver_later: true) }
  let(:mailer)      { instance_double(Epsilon::BridgeMailer, video_not_published: mail) }

  let(:status) { Fabricate(:status, account: account, text: 'Ma vidéo') }

  before do
    Fabricate('Epsilon::BridgeAccessGrant', account: account)
    allow(Epsilon::X).to receive(:enabled?).and_return(true)
    allow(Epsilon::XConnection).to receive(:sendable_for).and_return([connection])
    allow(connection).to receive(:client).and_return(client)
    allow(client).to receive_messages(upload_video: '777000', create_tweet: { 'data' => { 'id' => '424242' } })
    allow(Epsilon::BridgeMailer).to receive(:with).and_return(mailer)
    stub_request(:get, /.+/).to_return(status: 200, body: 'binary-video')
    Fabricate(:media_attachment, account: account, status: status, type: :video)
  end

  describe 'routing from SendWorker' do
    it 'moves video posts to the dedicated queue' do
      Epsilon::X::SendWorker.new.perform(status.id)

      expect(described_class).to have_enqueued_sidekiq_job(status.id)
      expect(client).to_not have_received(:create_tweet)
    end
  end

  describe '#perform' do
    it 'uploads the video then tweets with it, recording ledger and quota' do
      worker.perform(status.id)

      expect(client).to have_received(:upload_video).with(anything, total_bytes: anything, category: 'tweet_video')
      expect(client).to have_received(:create_tweet).with(text: 'Ma vidéo', media_ids: ['777000'])
      expect(Epsilon::XPostLink.where(direction: :sent, status_id: status.id, tweet_id: 424_242)).to exist
    end

    it 'refuses an over-long video for a standard account and mails the author (no retry)' do
      video = status.ordered_media_attachments.first
      allow(video.file).to receive(:meta).and_return({ 'original' => { 'duration' => 25.minutes.to_f } })
      allow(Status).to receive(:find_by).and_return(status)
      allow(status).to receive(:ordered_media_attachments).and_return([video])

      worker.perform(status.id)

      expect(client).to_not have_received(:create_tweet)
      expect(mailer).to have_received(:video_not_published).with('X', 'too_long_x')
    end

    it 'lets an upload failure raise for the Sidekiq retry (mail comes at exhaustion)' do
      allow(client).to receive(:upload_video).and_raise(Epsilon::X::Client::ApiError.new(422, 'processing failed'))

      expect { worker.perform(status.id) }.to raise_error(Epsilon::X::Client::ApiError)
      expect(client).to_not have_received(:create_tweet)
    end

    it 'mails the author when retries are exhausted' do
      described_class.within_sidekiq_retries_exhausted_block({ 'args' => [status.id] }) { nil }

      expect(Epsilon::BridgeMailer).to have_received(:with).with(recipient: status.account)
      expect(mailer).to have_received(:video_not_published).with('X', 'processing_failed')
    end
  end
end
