# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Epsilon : curation studio items API' do
  let(:curator_role) { Fabricate(:user_role, permissions: UserRole::FLAGS[:manage_taxonomies]) }
  let(:curator)      { Fabricate(:user, role: curator_role) }
  let(:token)        { Fabricate(:accessible_access_token, resource_owner_id: curator.id, scopes: 'read:statuses write:statuses') }
  let(:headers)      { { 'Authorization' => "Bearer #{token.token}" } }

  let(:feed)   { Epsilon::Curation::CuratedFeed.create!(name: 'Discover', slug: 'discover', state: :published) }
  let(:status) { Fabricate(:status) }

  describe 'permission gate' do
    let(:regular_user)  { Fabricate(:user) }
    let(:regular_token) { Fabricate(:accessible_access_token, resource_owner_id: regular_user.id, scopes: 'read:statuses write:statuses') }
    let(:regular_headers) { { 'Authorization' => "Bearer #{regular_token.token}" } }

    it 'refuses every studio endpoint without manage_taxonomies', :aggregate_failures do
      get '/api/v1/epsilon/curation/drafts', params: { feed_id: feed.id }, headers: regular_headers
      expect(response).to have_http_status(403)

      post '/api/v1/epsilon/curation/items', params: { feed_id: feed.id, status_id: status.id }, headers: regular_headers
      expect(response).to have_http_status(403)

      post "/api/v1/epsilon/curation/feeds/#{feed.id}/publish", headers: regular_headers
      expect(response).to have_http_status(403)
    end
  end

  describe 'POST /api/v1/epsilon/curation/items' do
    it 'adds a status to the draft board by default', :aggregate_failures do
      post '/api/v1/epsilon/curation/items', params: { feed_id: feed.id, status_id: status.id }, headers: headers

      expect(response).to have_http_status(200)
      expect(response.parsed_body[:state]).to eq 'draft'
      expect(feed.items.draft.pluck(:status_id)).to eq [status.id]
    end

    it 'publishes immediately with mode=publish' do
      post '/api/v1/epsilon/curation/items', params: { feed_id: feed.id, status_id: status.id, mode: 'publish' }, headers: headers

      expect(feed.items.published.pluck(:status_id)).to eq [status.id]
    end

    it 'accepts unlisted statuses (deliberate curator choice)' do
      unlisted = Fabricate(:status, visibility: :unlisted)

      post '/api/v1/epsilon/curation/items', params: { feed_id: feed.id, status_id: unlisted.id }, headers: headers

      expect(response).to have_http_status(200)
    end

    it 'refuses private statuses' do
      private_status = Fabricate(:status, visibility: :private)

      post '/api/v1/epsilon/curation/items', params: { feed_id: feed.id, status_id: private_status.id }, headers: headers

      expect(response).to have_http_status(422)
    end

    it 'refuses reblogs' do
      boost = Fabricate(:status, reblog: status)

      post '/api/v1/epsilon/curation/items', params: { feed_id: feed.id, status_id: boost.id }, headers: headers

      expect(response).to have_http_status(422)
    end
  end

  describe 'GET /api/v1/epsilon/curation/drafts' do
    it 'returns the draft board items with their serialized statuses', :aggregate_failures do
      item = feed.add_draft!(status)

      get '/api/v1/epsilon/curation/drafts', params: { feed_id: feed.id }, headers: headers

      expect(response).to have_http_status(200)
      expect(response.parsed_body[:items].pluck(:id)).to eq [item.id.to_s]
      expect(response.parsed_body[:statuses].pluck(:id)).to eq [status.id.to_s]
    end
  end

  describe 'GET /api/v1/epsilon/curation/memberships' do
    it 'returns the feed items holding the given statuses' do
      item = feed.add_published!(status)

      get '/api/v1/epsilon/curation/memberships', params: { status_ids: [status.id] }, headers: headers

      expect(response.parsed_body.pluck(:id)).to eq [item.id.to_s]
    end
  end

  describe 'PATCH /api/v1/epsilon/curation/feeds/:id/reorder' do
    it 'rewrites the draft order from the given item ids' do
      first  = feed.add_draft!(Fabricate(:status))
      second = feed.add_draft!(Fabricate(:status))

      patch "/api/v1/epsilon/curation/feeds/#{feed.id}/reorder", params: { item_ids: [second.id, first.id] }, headers: headers

      expect(feed.items.drafts_ordered.pluck(:id)).to eq [second.id, first.id]
    end
  end

  describe 'POST /api/v1/epsilon/curation/feeds/:id/publish' do
    it 'publishes the whole draft board and reports the count', :aggregate_failures do
      2.times { feed.add_draft!(Fabricate(:status)) }

      post "/api/v1/epsilon/curation/feeds/#{feed.id}/publish", headers: headers

      expect(response.parsed_body[:published]).to eq 2
      expect(feed.items.draft).to be_empty
      expect(feed.items.published.count).to eq 2
    end
  end

  describe 'DELETE /api/v1/epsilon/curation/items/:id' do
    it 'removes the item from the feed' do
      item = feed.add_published!(status)

      delete "/api/v1/epsilon/curation/items/#{item.id}", headers: headers

      expect(Epsilon::Curation::FeedItem.exists?(item.id)).to be false
    end
  end
end
