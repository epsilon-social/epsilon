# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::Curation::CuratedFeed do
  let(:feed) { described_class.create!(name: 'Discover', slug: 'discover', state: :published) }

  def draft!(feed, status = Fabricate(:status))
    feed.add_draft!(status)
  end

  describe '#add_draft!' do
    it 'appends drafts in insertion order', :aggregate_failures do
      first = draft!(feed)
      second = draft!(feed)

      expect(first.position).to be < second.position
      expect(first).to be_draft
    end

    it 'is a no-op when the status is already in the feed', :aggregate_failures do
      status = Fabricate(:status)
      item = feed.add_draft!(status)

      expect { expect(feed.add_draft!(status)).to eq item }
        .to_not change(feed.items, :count)
    end
  end

  describe '#add_published!' do
    it 'promotes an existing draft instead of duplicating it', :aggregate_failures do
      status = Fabricate(:status)
      item = feed.add_draft!(status)

      expect { feed.add_published!(status) }.to_not change(feed.items, :count)
      expect(item.reload).to be_published
    end

    it 'puts the new item on top of the feed' do
      existing = feed.add_published!(Fabricate(:status))
      newcomer = feed.add_published!(Fabricate(:status))

      expect(newcomer.position).to be > existing.position
    end

    it 're-enqueues the download of uncached remote media' do
      status = Fabricate(:status, account: Fabricate(:account, domain: 'example.com'))
      attachment = Fabricate(:media_attachment, status: status, remote_url: 'https://example.com/foo.png')
      attachment.update_columns(file_file_name: nil)

      feed.add_published!(status)

      expect(RedownloadMediaWorker).to have_enqueued_sidekiq_job(attachment.id)
    end
  end

  describe '#publish_drafts!' do
    it 'publishes every draft, preserving the composed order on top of the feed', :aggregate_failures do
      already_published = feed.add_published!(Fabricate(:status))
      top    = draft!(feed)
      middle = draft!(feed)
      bottom = draft!(feed)

      expect(feed.publish_drafts!).to eq 3

      [top, middle, bottom].each { |item| expect(item.reload).to be_published }
      expect(top.position).to be > middle.position
      expect(middle.position).to be > bottom.position
      expect(bottom.position).to be > already_published.position
    end

    it 'returns 0 when there is nothing to publish' do
      expect(feed.publish_drafts!).to eq 0
    end

    it 'keeps the position counter global across feeds (parent aggregation order)' do
      other_feed = described_class.create!(name: 'Events', slug: 'events', state: :published)
      older = feed.add_published!(Fabricate(:status))
      newer = other_feed.add_published!(Fabricate(:status))

      expect(newer.position).to be > older.position
    end
  end
end
