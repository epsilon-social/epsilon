# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::X::TokenRefresher do
  subject(:refresher) { described_class.new(connection) }

  let(:connection) do
    Fabricate(
      'Epsilon::XConnection',
      access_token: 'old-access',
      refresh_token: 'old-refresh',
      token_expires_at: expires_at
    )
  end

  let(:token_endpoint) { "#{Epsilon::X::Client::API_BASE}/2/oauth2/token" }

  around do |example|
    ClimateControl.modify EPSILON_X_CLIENT_ID: 'client-id', EPSILON_X_CLIENT_SECRET: 'client-secret' do
      example.run
    end
  end

  describe '#fresh_token!' do
    context 'when the token is still comfortably valid' do
      let(:expires_at) { 1.hour.from_now }

      it 'returns it without any HTTP call' do
        expect(refresher.fresh_token!).to eq 'old-access'
        expect(a_request(:post, token_endpoint)).to_not have_been_made
      end
    end

    context 'when the token is near expiry' do
      let(:expires_at) { 2.minutes.from_now }

      it 'refreshes and stores the rotated pair' do
        stub_request(:post, token_endpoint).to_return(
          status: 200,
          body: { access_token: 'new-access', refresh_token: 'new-refresh', expires_in: 7200 }.to_json
        )

        expect(refresher.fresh_token!).to eq 'new-access'

        connection.reload
        expect(connection.refresh_token).to eq 'new-refresh'
        expect(connection.token_expires_at).to be > 1.hour.from_now
      end

      it 'keeps the old refresh token when the response omits it' do
        stub_request(:post, token_endpoint).to_return(
          status: 200,
          body: { access_token: 'new-access', expires_in: 7200 }.to_json
        )

        refresher.fresh_token!

        expect(connection.reload.refresh_token).to eq 'old-refresh'
      end

      it 'marks the connection revoked on invalid_grant and raises' do
        stub_request(:post, token_endpoint).to_return(
          status: 400,
          body: { error: 'invalid_grant' }.to_json
        )

        expect { refresher.fresh_token! }.to raise_error(described_class::RefreshError)
        expect(connection.reload.status_revoked?).to be true
      end

      it 'raises without touching the connection on a transient failure' do
        stub_request(:post, token_endpoint).to_return(status: 503, body: 'upstream down')

        expect { refresher.fresh_token! }.to raise_error(described_class::RefreshError)
        expect(connection.reload.status_active?).to be true
        expect(connection.access_token).to eq 'old-access'
      end
    end

    context 'when the expiry is unknown' do
      let(:expires_at) { nil }

      it 'treats the token as stale and refreshes' do
        stub_request(:post, token_endpoint).to_return(
          status: 200,
          body: { access_token: 'new-access', refresh_token: 'new-refresh', expires_in: 7200 }.to_json
        )

        expect(refresher.fresh_token!).to eq 'new-access'
      end
    end
  end
end
