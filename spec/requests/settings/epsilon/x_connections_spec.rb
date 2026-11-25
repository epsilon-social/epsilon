# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Settings X connection (OAuth linking)' do
  let(:user) { Fabricate(:user) }

  let(:token_endpoint) { "#{Epsilon::X::Client::API_BASE}/2/oauth2/token" }
  let(:me_endpoint)    { %r{#{Epsilon::X::Client::API_BASE}/2/users/me}o }

  around do |example|
    ClimateControl.modify EPSILON_X_BRIDGE_ENABLED: 'true', EPSILON_X_CLIENT_ID: 'client-id', EPSILON_X_CLIENT_SECRET: 'client-secret' do
      example.run
    end
  end

  before do
    Fabricate('Epsilon::XAccessGrant', account: user.account)
    sign_in user
  end

  describe 'GET /settings/x_connection/new' do
    it 'redirects to the X authorize URL with PKCE and state' do
      get new_settings_x_connection_path

      expect(response).to have_http_status(302)
      location = response.headers['Location']
      expect(location).to start_with 'https://x.com/i/oauth2/authorize?'
      expect(location).to include 'code_challenge_method=S256'
      expect(location).to include 'client_id=client-id'
      expect(location).to include CGI.escape('tweet.write')
    end

    it 'is not found when the global kill-switch is off, even with a grant' do
      ClimateControl.modify EPSILON_X_BRIDGE_ENABLED: nil do
        get new_settings_x_connection_path
      end

      expect(response).to have_http_status(404)
    end

    it 'is not found for accounts without an access grant' do
      other = Fabricate(:user)
      sign_in other

      get new_settings_x_connection_path

      expect(response).to have_http_status(404)
    end

    it 'never reaches the X authorize page for suspended accounts' do
      user.account.suspend!

      get new_settings_x_connection_path

      expect(response).to have_http_status(302)
      expect(response.headers['Location']).to_not include('x.com')
    end
  end

  describe 'GET /settings/x_connection/callback' do
    def start_flow_and_extract_state
      get new_settings_x_connection_path
      Rack::Utils.parse_query(URI.parse(response.headers['Location']).query)['state']
    end

    it 'exchanges the code, identifies the X account and stores the connection' do
      state = start_flow_and_extract_state

      stub_request(:post, token_endpoint).to_return(
        status: 200,
        body: { access_token: 'access-1', refresh_token: 'refresh-1', expires_in: 7200 }.to_json
      )
      stub_request(:get, me_endpoint).to_return(
        status: 200,
        body: { data: { id: '424242', username: 'juliencros00', verified_type: 'none', protected: false } }.to_json
      )

      get callback_settings_x_connection_path, params: { code: 'auth-code', state: state }

      expect(response).to redirect_to(settings_x_connection_path)

      connection = Epsilon::XConnection.find_by(account: user.account)
      expect(connection).to be_present
      expect(connection.x_user_id).to eq 424_242
      expect(connection.x_username).to eq 'juliencros00'
      expect(connection.access_token).to eq 'access-1'
      expect(connection.refresh_token).to eq 'refresh-1'
      expect(connection.oauth2?).to be true
      expect(connection.status_active?).to be true
      expect(connection.send_enabled).to be true
      expect(connection.receive_enabled).to be true
    end

    it 'rejects a state mismatch without creating anything' do
      start_flow_and_extract_state

      get callback_settings_x_connection_path, params: { code: 'auth-code', state: 'forged' }

      expect(response).to redirect_to(settings_x_connection_path)
      expect(flash[:error]).to be_present
      expect(Epsilon::XConnection.where(account: user.account)).to_not exist
    end

    it 'handles user denial gracefully' do
      get callback_settings_x_connection_path, params: { error: 'access_denied' }

      expect(response).to redirect_to(settings_x_connection_path)
      expect(flash[:error]).to be_present
    end

    it 'refuses an X account already linked elsewhere and revokes the orphan tokens' do
      Fabricate('Epsilon::XConnection', x_user_id: 424_242)
      state = start_flow_and_extract_state

      stub_request(:post, token_endpoint).to_return(
        status: 200,
        body: { access_token: 'access-1', refresh_token: 'refresh-1', expires_in: 7200 }.to_json
      )
      stub_request(:get, me_endpoint).to_return(
        status: 200,
        body: { data: { id: '424242', username: 'juliencros00' } }.to_json
      )
      revoke_stub = stub_request(:post, "#{Epsilon::X::Client::API_BASE}/2/oauth2/revoke").to_return(status: 200, body: '{}')

      get callback_settings_x_connection_path, params: { code: 'auth-code', state: state }

      expect(flash[:error]).to be_present
      expect(Epsilon::XConnection.where(account: user.account)).to_not exist
      expect(revoke_stub).to have_been_requested
    end
  end

  describe 'GET /settings/x_connection' do
    it 'shows the link button when nothing is linked' do
      get settings_x_connection_path

      expect(response).to have_http_status(200)
      expect(response.body).to include 'Link my X account'
    end

    it 'shows the linked handle and the direction toggles once linked' do
      Fabricate('Epsilon::XConnection', account: user.account, x_username: 'juliencros00')

      get settings_x_connection_path

      expect(response.body).to include 'juliencros00'
      expect(response.body).to include 'epsilon_x_connection[send_enabled]'
    end
  end

  describe 'PUT /settings/x_connection' do
    it 'is not found (no mutation) for users without a grant, even with an existing connection' do
      other = Fabricate(:user)
      connection = Fabricate('Epsilon::XConnection', account: other.account, send_enabled: false)
      sign_in other

      put settings_x_connection_path, params: { epsilon_x_connection: { send_enabled: '1' } }

      expect(response).to have_http_status(404)
      expect(connection.reload.send_enabled).to be false
    end

    it 'never lets a user raise their own caps (mass assignment)' do
      connection = Fabricate('Epsilon::XConnection', account: user.account, send_daily_cap: 10)

      put settings_x_connection_path, params: { epsilon_x_connection: { send_enabled: '1', send_daily_cap: 999 } }

      expect(connection.reload.send_daily_cap).to eq 10
    end

    it 'updates the direction toggles' do
      connection = Fabricate('Epsilon::XConnection', account: user.account, send_enabled: false, receive_enabled: false)

      put settings_x_connection_path, params: { epsilon_x_connection: { send_enabled: '1', receive_enabled: '1' } }

      expect(response).to redirect_to(settings_x_connection_path)
      expect(connection.reload.send_enabled).to be true
      expect(connection.reload.receive_enabled).to be true
    end
  end

  describe 'DELETE /settings/x_connection' do
    it 'revokes the token and destroys the connection' do
      Fabricate('Epsilon::XConnection', account: user.account, access_token: 'access-1', refresh_token: 'refresh-1')
      revoke_stub = stub_request(:post, "#{Epsilon::X::Client::API_BASE}/2/oauth2/revoke").to_return(status: 200, body: '{}')

      delete settings_x_connection_path

      expect(response).to redirect_to(settings_x_connection_path)
      expect(revoke_stub).to have_been_requested
      expect(Epsilon::XConnection.where(account: user.account)).to_not exist
    end
  end
end
