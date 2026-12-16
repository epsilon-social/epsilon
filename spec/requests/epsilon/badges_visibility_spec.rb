# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Epsilon : badges visibility' do
  let(:badge)   { Fabricate('Epsilon::Badge') }
  let(:account) { Fabricate(:user).account }

  before { Epsilon::AccountBadge.create!(account: account, badge: badge) }

  describe 'federation (ActivityPub payloads)' do
    it 'never exposes badges on the actor document', :aggregate_failures do
      get "/users/#{account.username}", headers: { 'Accept' => 'application/activity+json' }

      expect(response).to have_http_status(200)
      expect(response.body.downcase).to_not include('badge')
    end

    it 'never exposes badges on a status document', :aggregate_failures do
      status = Fabricate(:status, account: account)

      get "/users/#{account.username}/statuses/#{status.id}", headers: { 'Accept' => 'application/activity+json' }

      expect(response).to have_http_status(200)
      expect(response.body.downcase).to_not include('badge')
    end
  end

  describe 'REST API (local-only attribute)' do
    it 'serializes the badge for a local account', :aggregate_failures do
      get "/api/v1/accounts/#{account.id}"

      expect(response).to have_http_status(200)

      badges = response.parsed_body[:epsilon_badges]
      expect(badges.pluck(:slug)).to eq [badge.slug]
    end

    it 'omits the attribute entirely for a remote account' do
      remote = Fabricate(:account, domain: 'remote.example')

      get "/api/v1/accounts/#{remote.id}"

      expect(response.parsed_body).to_not have_key(:epsilon_badges)
    end
  end
end
