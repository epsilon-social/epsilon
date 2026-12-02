# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::Linkedin::SendWorker do
  subject(:worker) { described_class.new }

  let(:account)     { Fabricate(:account) }
  let(:status)      { Fabricate(:status, account: account, text: 'Bonjour LinkedIn') }
  let(:client)      { instance_double(Epsilon::Linkedin::Client) }
  let!(:connection) { Fabricate('Epsilon::LinkedinConnection', account: account, token_expires_at: 30.days.from_now) }

  before do
    Fabricate('Epsilon::BridgeAccessGrant', account: account)
    allow(Epsilon::Linkedin).to receive(:enabled?).and_return(true)
    allow(Epsilon::LinkedinConnection).to receive(:sendable_for).and_return([connection])
    allow(connection).to receive(:client).and_return(client)
    allow(client).to receive(:create_post).and_return('urn:li:share:12345')
  end

  describe '#perform' do
    it 'publishes an eligible status and records the sent link' do
      worker.perform(status.id)

      expect(client).to have_received(:create_post)
        .with(author_urn: connection.member_urn, text: 'Bonjour LinkedIn', visibility: 'PUBLIC', content: nil)
      expect(Epsilon::LinkedinPostLink.where(direction: :sent, status_id: status.id, linkedin_post_urn: 'urn:li:share:12345')).to exist
    end

    it 'sends followers-only statuses with CONNECTIONS visibility' do
      followers_only = Fabricate(:status, account: account, text: 'Entre nous', visibility: :private)

      worker.perform(followers_only.id)

      expect(client).to have_received(:create_post).with(hash_including(visibility: 'CONNECTIONS'))
    end

    it 'still skips unlisted and direct statuses' do
      unlisted = Fabricate(:status, account: account, visibility: :unlisted)

      worker.perform(unlisted.id)

      expect(client).to_not have_received(:create_post)
    end

    it 'converts an eligible poll into a real LinkedIn poll, rounded up' do
      poll   = Fabricate(:poll, account: account, options: %w(Oui Non), expires_at: 2.days.from_now, multiple: false)
      polled = Fabricate(:status, account: account, text: 'Votre avis ?', poll: poll)

      worker.perform(polled.id)

      expect(client).to have_received(:create_post).with(
        hash_including(
          text: 'Votre avis ?',
          content: { poll: { question: 'Votre avis ?', options: [{ text: 'Oui' }, { text: 'Non' }], settings: { duration: 'THREE_DAYS' } } }
        )
      )
    end

    it 'falls back to hard text for a multiple-choice poll' do
      poll   = Fabricate(:poll, account: account, options: %w(A B), expires_at: 2.days.from_now, multiple: true)
      polled = Fabricate(:status, account: account, text: 'Choix multiples', poll: poll)

      worker.perform(polled.id)

      expect(client).to have_received(:create_post).with(hash_including(content: nil, text: include('· A')))
    end

    it 'sends a single image as media content with its alt text' do
      with_image = Fabricate(:status, account: account, text: 'Photo !')
      Fabricate(:media_attachment, account: account, status: with_image, type: :image, description: 'un chat')
      stub_request(:get, /.+/).to_return(status: 200, body: 'binary')
      allow(client).to receive(:upload_image).and_return('urn:li:image:IMG1')

      worker.perform(with_image.id)

      expect(client).to have_received(:create_post)
        .with(hash_including(content: { media: { id: 'urn:li:image:IMG1', altText: 'un chat' } }))
    end

    it 'sends several images as multiImage content' do
      with_images = Fabricate(:status, account: account, text: 'Album')
      2.times { Fabricate(:media_attachment, account: account, status: with_images, type: :image) }
      stub_request(:get, /.+/).to_return(status: 200, body: 'binary')
      allow(client).to receive(:upload_image).and_return('urn:li:image:IMG1', 'urn:li:image:IMG2')

      worker.perform(with_images.id)

      expect(client).to have_received(:create_post).with(
        hash_including(content: { multiImage: { images: [{ id: 'urn:li:image:IMG1' }, { id: 'urn:li:image:IMG2' }] } })
      )
    end

    it 'degrades to text-only when every image upload fails' do
      with_image = Fabricate(:status, account: account, text: 'Photo !')
      Fabricate(:media_attachment, account: account, status: with_image, type: :image)
      stub_request(:get, /.+/).to_return(status: 500, body: '')

      worker.perform(with_image.id)

      expect(client).to have_received(:create_post).with(hash_including(text: 'Photo !', content: nil))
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

    it 'relays an X-imported post when the x origin is accepted (hub default)' do
      imported = Fabricate(:status, account: account, text: 'Venu de X')
      Fabricate('Epsilon::XPostLink', direction: :received, status: imported)

      worker.perform(imported.id)

      expect(client).to have_received(:create_post)
    end

    it 'skips an X-imported post when the x origin is opted out' do
      connection.update!(accepted_origins: %w(native youtube))
      imported = Fabricate(:status, account: account, text: 'Venu de X')
      Fabricate('Epsilon::XPostLink', direction: :received, status: imported)

      worker.perform(imported.id)

      expect(client).to_not have_received(:create_post)
    end

    it 'skips a native post when native is opted out, without touching other origins' do
      connection.update!(accepted_origins: %w(x youtube))

      worker.perform(status.id)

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

    it 'stops at the unified daily send quota' do
      quota = Epsilon::Bridge::Quota.new
      10.times { |i| quota.track_sent!(account.id, "other-#{i}") }

      worker.perform(status.id)

      expect(client).to_not have_received(:create_post)
    end

    it 'still sends a post already counted by another bridge when the quota is full' do
      quota = Epsilon::Bridge::Quota.new
      10.times { |i| quota.track_sent!(account.id, "other-#{i}") }
      quota.track_sent!(account.id, status.id) # counted by the X sender
      Epsilon::Bridge::Burst.new.unfreeze!(account.id) # synthetic fill trips the burst detector

      worker.perform(status.id)

      expect(client).to have_received(:create_post)
    end

    it 'marks the connection errored on 401/403' do
      allow(client).to receive(:create_post).and_raise(Epsilon::Linkedin::Client::ApiError.new(401, 'expired token'))

      worker.perform(status.id)

      expect(connection.reload.status_error?).to be true
    end
  end
end
