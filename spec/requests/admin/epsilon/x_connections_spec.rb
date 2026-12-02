# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Admin X bridge (access grants & connections)' do
  let(:admin) { Fabricate(:user, role: UserRole.find_by(name: 'Admin')) }

  before { sign_in admin }

  describe 'authorization (every door, not just the page)' do
    let(:intruder) { Fabricate(:user) }
    let(:victim)   { Fabricate(:account, username: 'secret_tester') }

    before do
      Fabricate('Epsilon::BridgeAccessGrant', account: victim)
      Fabricate('Epsilon::XConnection', account: victim, send_daily_cap: 10)
      sign_in intruder
    end

    it 'forbids reading the list — and the 403 body leaks no tester data' do
      get admin_epsilon_x_connections_path

      expect(response).to have_http_status(403)
      expect(response.body).to_not include 'secret_tester'
    end

    it 'forbids reading a detail page without leaking the record' do
      get admin_epsilon_x_connection_path(victim.id)

      expect(response).to have_http_status(403)
      expect(response.body).to_not include 'secret_tester'
    end

    it 'forbids granting access by direct POST (no self-granting)' do
      post admin_epsilon_x_connections_path, params: { username: intruder.account.username }

      expect(response).to have_http_status(403)
      expect(Epsilon::BridgeAccessGrant.where(account: intruder.account)).to_not exist
      expect(Epsilon::X.allowed_account?(intruder.account)).to be false
    end

    it 'forbids mutating caps by direct PUT' do
      put admin_epsilon_x_connection_path(victim.id), params: { epsilon_x_connection: { send_daily_cap: 999 } }

      expect(response).to have_http_status(403)
      expect(Epsilon::XConnection.find_by(account: victim).send_daily_cap).to eq 10
    end

    it 'forbids revoking or unlinking by direct DELETE' do
      delete admin_epsilon_x_connection_path(victim.id)
      expect(response).to have_http_status(403)

      delete unlink_admin_epsilon_x_connection_path(victim.id)
      expect(response).to have_http_status(403)

      expect(Epsilon::BridgeAccessGrant.where(account: victim)).to exist
      expect(Epsilon::XConnection.where(account: victim)).to exist
    end

    it 'gives logged-out visitors the same opaque 403, with no data' do
      sign_out intruder

      get admin_epsilon_x_connections_path

      expect(response).to have_http_status(403)
      expect(response.body).to_not include 'secret_tester'
    end
  end

  describe 'GET /admin/epsilon/x_connections' do
    it 'lists grants with their link state and supports username search' do
      granted = Fabricate(:account, username: 'alice_tester')
      Fabricate('Epsilon::BridgeAccessGrant', account: granted, granted_by_account: admin.account)
      Fabricate('Epsilon::XConnection', account: granted, x_username: 'alice_on_x')
      Fabricate('Epsilon::BridgeAccessGrant', account: Fabricate(:account, username: 'bob_tester'))

      get admin_epsilon_x_connections_path

      expect(response.body).to include('alice_tester').and include('alice_on_x').and include('bob_tester')

      get admin_epsilon_x_connections_path, params: { q: 'alice' }

      expect(response.body).to include('alice_tester')
      expect(response.body).to_not include('bob_tester')
    end
  end

  describe 'POST /admin/epsilon/x_connections' do
    it 'grants access by username' do
      account = Fabricate(:account, username: 'new_tester', created_at: 30.days.ago)

      post admin_epsilon_x_connections_path, params: { username: '@new_tester' }

      expect(response).to redirect_to(admin_epsilon_x_connections_path)
      grant = Epsilon::BridgeAccessGrant.find_by(account: account)
      expect(grant).to be_present
      expect(grant.granted_by_account).to eq admin.account

      ClimateControl.modify EPSILON_X_BRIDGE_ENABLED: 'true' do
        expect(Epsilon::X.allowed_account?(account)).to be true
      end
    end

    it 'grants young accounts but warns the admin (anti-bot signal)' do
      account = Fabricate(:account, username: 'fresh_tester')

      post admin_epsilon_x_connections_path, params: { username: 'fresh_tester' }

      expect(flash[:warning]).to be_present
      expect(Epsilon::BridgeAccessGrant.find_by(account: account)).to be_present
    end

    it 'rejects unknown usernames' do
      post admin_epsilon_x_connections_path, params: { username: 'ghost' }

      expect(flash[:error]).to be_present
      expect(Epsilon::BridgeAccessGrant.count).to eq 0
    end
  end

  describe 'PUT /admin/epsilon/x_connections/:account_id' do
    it 'updates caps and toggles' do
      account = Fabricate(:account)
      Fabricate('Epsilon::BridgeAccessGrant', account: account)
      connection = Fabricate('Epsilon::XConnection', account: account)

      put admin_epsilon_x_connection_path(account.id),
          params: { epsilon_x_connection: { send_enabled: '0', receive_enabled: '1' }, epsilon_bridge_access_grant: { send_daily_cap: 25, receive_daily_cap: 15 } }

      grant = Epsilon::BridgeAccessGrant.find_by(account: account)
      expect(grant.send_daily_cap).to eq 25
      expect(grant.receive_daily_cap).to eq 15
      expect(connection.reload.send_enabled).to be false
    end
  end

  describe 'DELETE /admin/epsilon/x_connections/:account_id/unlink' do
    it 'destroys the connection but keeps the grant' do
      account = Fabricate(:account)
      Fabricate('Epsilon::BridgeAccessGrant', account: account)
      Fabricate('Epsilon::XConnection', account: account, access_token: 'tok', refresh_token: 'ref')
      revoke_stub = stub_request(:post, "#{Epsilon::X::Client::API_BASE}/2/oauth2/revoke").to_return(status: 200, body: '{}')

      ClimateControl.modify EPSILON_X_CLIENT_ID: 'id', EPSILON_X_CLIENT_SECRET: 'secret' do
        delete unlink_admin_epsilon_x_connection_path(account.id)
      end

      expect(revoke_stub).to have_been_requested
      expect(Epsilon::XConnection.where(account: account)).to_not exist
      expect(Epsilon::BridgeAccessGrant.where(account: account)).to exist
    end
  end

  describe 'GET /admin/epsilon/x_connections/costs' do
    let(:connection) { Fabricate('Epsilon::XConnection', account: Fabricate(:account, username: 'spender')) }

    before do
      Fabricate('Epsilon::BridgeAccessGrant', account: connection.account)
      Epsilon::XOperationRollup.create!(connection: connection, day: Time.zone.today, sent_plain: 4, sent_with_link: 2, received: 10)
      Epsilon::XOperationRollup.create!(connection: connection, day: 2.days.ago.to_date, sent_plain: 1, received: 5)
    end

    it 'renders the overview boxes' do
      get costs_admin_epsilon_x_connections_path

      expect(response).to have_http_status(200)
      expect(response.body).to include 'Cost this month'
      expect(response.body).to include 'spender'
    end

    it 'serves the series as JSON with computed costs and filled gaps' do
      get costs_admin_epsilon_x_connections_path(format: :json), params: { period: '7d' }

      payload = response.parsed_body
      expect(payload['granularity']).to eq 'day'
      expect(payload['points'].size).to eq 7

      today = payload['points'].last
      expect(today['sent_with_link']).to eq 2
      expect(today['cost']).to be_within(0.0001).of((4 * 0.015) + (2 * 0.20) + (10 * 0.005))
      expect(payload['points'][2]['operations']).to eq 0
    end

    it 'filters the series by tester username' do
      other = Fabricate('Epsilon::XConnection')
      Epsilon::XOperationRollup.create!(connection: other, day: Time.zone.today, sent_plain: 50)

      get costs_admin_epsilon_x_connections_path(format: :json), params: { period: '7d', username: '@spender' }

      expect(response.parsed_body['points'].last['sent_plain']).to eq 4
    end

    it 'is forbidden for non-staff' do
      sign_in Fabricate(:user)

      get costs_admin_epsilon_x_connections_path

      expect(response).to have_http_status(403)
    end
  end

  describe 'PATCH /admin/epsilon/x_connections/update_cap' do
    it 'updates the circuit breaker and the budget honors it immediately' do
      patch update_cap_admin_epsilon_x_connections_path, params: { global_daily_ops_cap: 500 }

      expect(response).to redirect_to(costs_admin_epsilon_x_connections_path)
      expect(Epsilon::XSetting.global_daily_ops_cap).to eq 500
      expect(Epsilon::X::Budget.new.global_cap).to eq 500
    end

    it 'rejects invalid values' do
      patch update_cap_admin_epsilon_x_connections_path, params: { global_daily_ops_cap: 0 }

      expect(flash[:error]).to be_present
      expect(Epsilon::XSetting.where(key: Epsilon::XSetting::GLOBAL_CAP_KEY)).to_not exist
    end

    it 'is forbidden for non-staff' do
      sign_in Fabricate(:user)

      patch update_cap_admin_epsilon_x_connections_path, params: { global_daily_ops_cap: 500 }

      expect(response).to have_http_status(403)
      expect(Epsilon::XSetting.where(key: Epsilon::XSetting::GLOBAL_CAP_KEY)).to_not exist
    end
  end

  describe 'DELETE /admin/epsilon/x_connections/:account_id' do
    it 'revokes everything: connection and grant' do
      account = Fabricate(:account)
      Fabricate('Epsilon::BridgeAccessGrant', account: account)
      Fabricate('Epsilon::XConnection', account: account, access_token: 'tok', refresh_token: 'ref')
      stub_request(:post, "#{Epsilon::X::Client::API_BASE}/2/oauth2/revoke").to_return(status: 200, body: '{}')

      ClimateControl.modify EPSILON_X_CLIENT_ID: 'id', EPSILON_X_CLIENT_SECRET: 'secret' do
        delete admin_epsilon_x_connection_path(account.id)
      end

      expect(Epsilon::XConnection.where(account: account)).to_not exist
      expect(Epsilon::BridgeAccessGrant.where(account: account)).to_not exist
      expect(Epsilon::X.allowed_account?(account)).to be false
    end
  end
end
