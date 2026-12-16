# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Epsilon : curated feed public statuses' do
  let(:feed) { Epsilon::Curation::CuratedFeed.create!(name: 'Discover', slug: 'discover', state: :published) }

  def response_ids
    response.parsed_body.pluck(:id)
  end

  it 'renders by curation order (publication stack), not chronologically', :aggregate_failures do
    oldest_status = Fabricate(:status)
    newest_status = Fabricate(:status)
    # Publish the newest first: curation order must win over status age.
    feed.add_published!(newest_status)
    feed.add_published!(oldest_status)

    get "/api/v1/epsilon/curated_feeds/#{feed.slug}/statuses"

    expect(response).to have_http_status(200)
    expect(response_ids).to eq [oldest_status.id.to_s, newest_status.id.to_s]
  end

  it 'aggregates the currently-active children into the parent feed', :aggregate_failures do
    child = Epsilon::Curation::CuratedFeed.create!(name: 'World', slug: 'world', state: :published, parent: feed)
    draft_child = Epsilon::Curation::CuratedFeed.create!(name: 'WIP', slug: 'wip', state: :draft, parent: feed)
    child_status = Fabricate(:status)
    hidden_status = Fabricate(:status)
    child.add_published!(child_status)
    draft_child.add_published!(hidden_status)

    get "/api/v1/epsilon/curated_feeds/#{feed.slug}/statuses"

    expect(response_ids).to include(child_status.id.to_s)
    expect(response_ids).to_not include(hidden_status.id.to_s)
  end

  it 'hides statuses from suspended authors without uncurating them', :aggregate_failures do
    kept      = Fabricate(:status)
    suspended = Fabricate(:status)
    feed.add_published!(kept)
    feed.add_published!(suspended)
    suspended.account.suspend!

    get "/api/v1/epsilon/curated_feeds/#{feed.slug}/statuses"

    expect(response_ids).to eq [kept.id.to_s]
    expect(feed.items.published.count).to eq 2
  end

  it 'paginates on curation position with max_id', :aggregate_failures do
    statuses = Array.new(3) { Fabricate(:status) }
    items = statuses.map { |status| feed.add_published!(status) }

    get "/api/v1/epsilon/curated_feeds/#{feed.slug}/statuses", params: { max_id: items.last.position }

    expect(response_ids).to eq [statuses[1].id.to_s, statuses[0].id.to_s]
  end
end
