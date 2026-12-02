# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::Linkedin::VideoSendWorker do
  subject(:worker) { described_class.new }

  let(:account)     { Fabricate(:account) }
  let(:client)      { instance_double(Epsilon::Linkedin::Client) }
  let!(:connection) { Fabricate('Epsilon::LinkedinConnection', account: account, token_expires_at: 30.days.from_now) }
  let(:mail)        { instance_double(ActionMailer::MessageDelivery, deliver_later: true) }
  let(:mailer)      { instance_double(Epsilon::BridgeMailer, video_not_published: mail) }

  let(:status) { Fabricate(:status, account: account, text: 'Ma vidéo pro') }

  before do
    Fabricate('Epsilon::BridgeAccessGrant', account: account)
    allow(Epsilon::Linkedin).to receive(:enabled?).and_return(true)
    allow(Epsilon::LinkedinConnection).to receive(:sendable_for).and_return([connection])
    allow(connection).to receive(:client).and_return(client)
    allow(client).to receive_messages(upload_video: 'urn:li:video:V1', create_post: 'urn:li:ugcPost:99')
    allow(Epsilon::BridgeMailer).to receive(:with).and_return(mailer)
    stub_request(:get, /.+/).to_return(status: 200, body: 'binary-video')
    Fabricate(:media_attachment, account: account, status: status, type: :video)
  end

  describe 'routing from SendWorker' do
    it 'moves video posts to the dedicated queue' do
      Epsilon::Linkedin::SendWorker.new.perform(status.id)

      expect(described_class).to have_enqueued_sidekiq_job(status.id)
      expect(client).to_not have_received(:create_post)
    end
  end

  describe '#perform' do
    it 'uploads the video then posts with it as media content' do
      worker.perform(status.id)

      expect(client).to have_received(:upload_video).with(anything, owner_urn: connection.member_urn, file_size: anything)
      expect(client).to have_received(:create_post).with(hash_including(content: { media: { id: 'urn:li:video:V1' } }))
      expect(Epsilon::LinkedinPostLink.where(direction: :sent, status_id: status.id, linkedin_post_urn: 'urn:li:ugcPost:99')).to exist
    end

    it 'refuses a too-short video and mails the author (no retry)' do
      video = status.ordered_media_attachments.first
      allow(video.file).to receive(:meta).and_return({ 'original' => { 'duration' => 1.5 } })
      allow(Status).to receive(:find_by).and_return(status)
      allow(status).to receive(:ordered_media_attachments).and_return([video])

      worker.perform(status.id)

      expect(client).to_not have_received(:create_post)
      expect(mailer).to have_received(:video_not_published).with('LinkedIn', 'too_short_linkedin')
    end

    it 'mails the author when retries are exhausted' do
      described_class.within_sidekiq_retries_exhausted_block({ 'args' => [status.id] }) { nil }

      expect(mailer).to have_received(:video_not_published).with('LinkedIn', 'processing_failed')
    end
  end
end
