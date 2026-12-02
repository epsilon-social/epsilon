# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Settings LinkedIn connection (OAuth linking)' do
  let(:user) { Fabricate(:user) }

  let(:token_endpoint) { Epsilon::Linkedin::OAuthFlow::TOKEN_URL }
  let(:userinfo_endpoint) { "#{Epsilon::Linkedin::Client::API_BASE}/v2/userinfo" }

  around do |example|
    ClimateControl.modify(
      EPSILON_X_BRIDGE_ENABLED: 'true',
      EPSILON_LINKEDIN_BRIDGE_ENABLED: 'true',
      EPSILON_LINKEDIN_CLIENT_ID: 'li-client-id',
      EPSILON_LINKEDIN_CLIENT_SECRET: 'li-client-secret'
    ) do
      example.run
    end
  end

  before do
    Fabricate('Epsilon::BridgeAccessGrant', account: user.account)
    sign_in user
  end

  describe 'GET /settings/linkedin_connection/new' do
    it 'redirects to the LinkedIn authorize URL with state and the send scopes' do
      get new_settings_linkedin_connection_path

      expect(response).to have_http_status(302)
      location = response.headers['Location']
      expect(location).to start_with 'https://www.linkedin.com/oauth/v2/authorization?'
      expect(location).to include 'client_id=li-client-id'
      expect(location).to include CGI.escape('w_member_social')
      expect(location).to include 'state='
    end

    it 'is not found without a bridge grant' do
      sign_in Fabricate(:user)

      get new_settings_linkedin_connection_path

      expect(response).to have_http_status(404)
    end

    it 'is not found when the LinkedIn kill-switch is off' do
      ClimateControl.modify EPSILON_LINKEDIN_BRIDGE_ENABLED: nil do
        get new_settings_linkedin_connection_path
      end

      expect(response).to have_http_status(404)
    end
  end

  describe 'GET /settings/linkedin_connection/callback' do
    def start_flow_and_extract_state
      get new_settings_linkedin_connection_path
      Rack::Utils.parse_query(URI.parse(response.headers['Location']).query)['state']
    end

    it 'exchanges the code, identifies the member and stores the connection with send enabled' do
      state = start_flow_and_extract_state

      stub_request(:post, token_endpoint).to_return(
        status: 200,
        body: { access_token: 'li-access', expires_in: 60.days.to_i }.to_json
      )
      stub_request(:get, userinfo_endpoint).to_return(
        status: 200,
        body: { sub: 'abc123', name: 'Julien Cros' }.to_json
      )

      get callback_settings_linkedin_connection_path, params: { code: 'auth-code', state: state }

      expect(response).to redirect_to(settings_x_connection_path)

      connection = Epsilon::LinkedinConnection.find_by(account: user.account)
      expect(connection).to have_attributes(
        linkedin_member_id: 'abc123',
        linkedin_name: 'Julien Cros',
        access_token: 'li-access',
        send_enabled: true,
        status_active?: true
      )
    end

    it 'rejects a state mismatch without creating anything' do
      start_flow_and_extract_state

      get callback_settings_linkedin_connection_path, params: { code: 'auth-code', state: 'forged' }

      expect(flash[:error]).to be_present
      expect(Epsilon::LinkedinConnection.where(account: user.account)).to_not exist
    end

    it 'refuses a LinkedIn account already linked to another Epsilon account' do
      Fabricate('Epsilon::LinkedinConnection', linkedin_member_id: 'abc123')
      state = start_flow_and_extract_state

      stub_request(:post, token_endpoint).to_return(status: 200, body: { access_token: 'li-access', expires_in: 1 }.to_json)
      stub_request(:get, userinfo_endpoint).to_return(status: 200, body: { sub: 'abc123', name: 'X' }.to_json)

      get callback_settings_linkedin_connection_path, params: { code: 'auth-code', state: state }

      expect(flash[:error]).to be_present
      expect(Epsilon::LinkedinConnection.where(account: user.account)).to_not exist
    end
  end

  describe 'the Linked accounts page' do
    it 'shows the LinkedIn card alongside the X one' do
      Fabricate('Epsilon::LinkedinConnection', account: user.account, linkedin_name: 'Julien Cros')

      get settings_x_connection_path

      expect(response.body).to include 'Julien Cros'
      expect(response.body).to include flow_settings_x_connection_path(id: 'epsilon_to_linkedin')
    end
  end

  describe 'PUT /settings/linkedin_connection' do
    it 'updates the send toggle' do
      connection = Fabricate('Epsilon::LinkedinConnection', account: user.account, send_enabled: true)

      put settings_linkedin_connection_path, params: { epsilon_linkedin_connection: { send_enabled: '0' } }

      expect(connection.reload.send_enabled).to be false
    end
  end

  describe 'DELETE /settings/linkedin_connection' do
    it 'destroys the connection' do
      Fabricate('Epsilon::LinkedinConnection', account: user.account)

      delete settings_linkedin_connection_path

      expect(Epsilon::LinkedinConnection.where(account: user.account)).to_not exist
    end
  end
end
