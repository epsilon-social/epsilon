# frozen_string_literal: true

require 'rails_helper'

# latest_item_at drives the client-side "new content" dots: newest published
# item per feed, aggregated across children for a parent, draft items and
# empty feeds excluded. Everything is computed at read time — no migration,
# no per-user state.
RSpec.describe 'Epsilon : Curated feeds freshness (latest_item_at)' do
  let(:parent_feed) { Epsilon::Curation::CuratedFeed.create!(name: 'Discover', slug: 'discover', state: :published) }
  let(:child_feed)  { Epsilon::Curation::CuratedFeed.create!(name: 'World', slug: 'world', state: :published, parent: parent_feed) }
  let(:empty_feed)  { Epsilon::Curation::CuratedFeed.create!(name: 'Empty', slug: 'empty', state: :published) }

  def feed_payload(slug)
    response.parsed_body.find { |feed| feed[:slug] == slug }
  end

  it 'exposes the newest published item per feed and aggregates children into the parent', :aggregate_failures do
    parent_feed.add_published!(Fabricate(:status)).update!(updated_at: 2.days.ago)
    child_feed.add_published!(Fabricate(:status)).update!(updated_at: 1.hour.ago)
    empty_feed

    get '/api/v1/epsilon/curated_feeds'

    expect(response).to have_http_status(200)

    # The parent's own newest item is 2 days old, but its child has a fresher
    # one — a parent aggregates its children's content, so it surfaces it.
    expect(Time.zone.parse(feed_payload('discover')[:latest_item_at])).to be_within(1.second).of(1.hour.ago)

    child_payload = feed_payload('discover')[:children].find { |child| child[:slug] == 'world' }
    expect(Time.zone.parse(child_payload[:latest_item_at])).to be_within(1.second).of(1.hour.ago)

    expect(feed_payload('empty')[:latest_item_at]).to be_nil
  end

  it 'ignores draft (unpublished) items' do
    Epsilon::Curation::FeedItem.create!(curated_feed: parent_feed, status: Fabricate(:status), state: :draft)

    get '/api/v1/epsilon/curated_feeds'

    expect(feed_payload('discover')[:latest_item_at]).to be_nil
  end
end
