# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::CurationMediaVacuumExtension do
  subject { Vacuum::MediaAttachmentsVacuum.new(retention_period) }

  let(:retention_period) { 7.days }
  let(:remote_account) { Fabricate(:account, domain: 'example.com') }

  let(:feed) { Epsilon::Curation::CuratedFeed.create!(name: 'Discover', slug: 'discover', state: :published) }

  let(:curated_status) { Fabricate(:status, account: remote_account) }
  let(:drafted_status) { Fabricate(:status, account: remote_account) }
  let(:plain_status)   { Fabricate(:status, account: remote_account) }

  let!(:curated_media) { old_remote_media_for(curated_status) }
  let!(:drafted_media) { old_remote_media_for(drafted_status) }
  let!(:plain_media)   { old_remote_media_for(plain_status) }

  def old_remote_media_for(status)
    Fabricate(
      :media_attachment,
      remote_url: 'https://example.com/foo.png',
      status: status,
      created_at: (retention_period + 1.day).ago,
      updated_at: (retention_period + 1.day).ago
    )
  end

  before do
    Epsilon::Curation::FeedItem.create!(curated_feed: feed, status: curated_status, state: :published)
    Epsilon::Curation::FeedItem.create!(curated_feed: feed, status: drafted_status, state: :draft)
  end

  describe '#perform' do
    it 'keeps the media of published curated items and still purges the rest', :aggregate_failures do
      subject.perform

      expect(curated_media.reload.file).to_not be_blank # published curated item: kept
      expect(drafted_media.reload.file).to be_blank     # draft item: no exemption
      expect(plain_media.reload.file).to be_blank       # native purge preserved
    end
  end
end
