# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Epsilon : curation studio search API' do
  let(:curator_role) { Fabricate(:user_role, permissions: UserRole::FLAGS[:manage_taxonomies]) }
  let(:curator)      { Fabricate(:user, role: curator_role) }
  let(:token)        { Fabricate(:accessible_access_token, resource_owner_id: curator.id, scopes: 'read:statuses write:statuses') }
  let(:headers)      { { 'Authorization' => "Bearer #{token.token}" } }

  describe 'GET /api/v1/epsilon/curation/category_statuses' do
    let(:category) { Fabricate(:epsilon_category_master) }

    def categorize(status)
      Fabricate(:epsilon_local_post_categorization, status: status, category_master: category, is_validated: true)
      status
    end

    it 'returns only public, non-reblog statuses of the category', :aggregate_failures do
      public_status   = categorize(Fabricate(:status))
      unlisted_status = categorize(Fabricate(:status, visibility: :unlisted))
      boost           = categorize(Fabricate(:status, reblog: Fabricate(:status)))
      uncategorized   = Fabricate(:status)

      get '/api/v1/epsilon/curation/category_statuses', params: { category_id: category.id }, headers: headers

      expect(response).to have_http_status(200)
      ids = response.parsed_body.pluck(:id)
      expect(ids).to include(public_status.id.to_s)
      expect(ids).to_not include(unlisted_status.id.to_s)
      expect(ids).to_not include(boost.id.to_s)
      expect(ids).to_not include(uncategorized.id.to_s)
    end

    it 'is refused without the curation permission' do
      user = Fabricate(:user)
      user_token = Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: 'read:statuses')

      get '/api/v1/epsilon/curation/category_statuses', params: { category_id: category.id }, headers: { 'Authorization' => "Bearer #{user_token.token}" }

      expect(response).to have_http_status(403)
    end
  end

  describe 'POST /api/v1/epsilon/curation/import_account' do
    it 'queues an outbox import for a remote account', :aggregate_failures do
      remote = Fabricate(:account, domain: 'remote.example')

      post '/api/v1/epsilon/curation/import_account', params: { account_id: remote.id }, headers: headers

      expect(response).to have_http_status(202)
      expect(Epsilon::Curation::FetchOutboxWorker).to have_enqueued_sidekiq_job(remote.id)
    end

    it 'refuses local accounts' do
      local = Fabricate(:account)

      post '/api/v1/epsilon/curation/import_account', params: { account_id: local.id }, headers: headers

      expect(response).to have_http_status(422)
    end
  end
end
