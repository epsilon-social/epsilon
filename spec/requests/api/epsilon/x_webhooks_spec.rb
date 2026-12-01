# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'X bridge webhook endpoint' do
  around do |example|
    ClimateControl.modify EPSILON_X_BRIDGE_ENABLED: 'true', EPSILON_X_CLIENT_SECRET: 'client-secret' do
      example.run
    end
  end

  def signature_for(body)
    "sha256=#{Base64.strict_encode64(OpenSSL::HMAC.digest('SHA256', 'client-secret', body))}"
  end

  def deliver(body, signature: nil)
    post api_epsilon_x_webhook_path,
         params: body,
         headers: {
           'CONTENT_TYPE' => 'application/json',
           'X-Twitter-Webhooks-Signature-OAuth2' => signature || signature_for(body),
         }
  end

  describe 'GET (CRC challenge)' do
    it 'answers with the HMAC response token' do
      get api_epsilon_x_webhook_path, params: { crc_token: 'challenge' }

      expect(response).to have_http_status(200)
      expect(response.parsed_body['response_token']).to eq signature_for('challenge')
    end

    it 'rejects a GET without crc_token' do
      get api_epsilon_x_webhook_path

      expect(response).to have_http_status(400)
    end
  end

  describe 'POST (event delivery)' do
    let!(:connection) { Fabricate('Epsilon::XConnection', x_user_id: 9_111_222) }

    it 'triggers a poll for the matching receivable connection' do
      deliver({ event_type: 'post.create', data: { user_id: '9111222' } }.to_json)

      expect(response).to have_http_status(200)
      expect(Epsilon::X::ReceiveWorker).to have_enqueued_sidekiq_job(connection.id)
    end

    it 'finds user ids anywhere in a loosely-shaped payload' do
      deliver({ events: [{ payload: { post: { author_id: 9_111_222 } } }] }.to_json)

      expect(Epsilon::X::ReceiveWorker).to have_enqueued_sidekiq_job(connection.id)
    end

    it 'rejects an invalid signature without enqueuing anything' do
      deliver({ data: { user_id: '9111222' } }.to_json, signature: 'sha256=forged')

      expect(response).to have_http_status(401)
      expect(Epsilon::X::ReceiveWorker).to_not have_enqueued_sidekiq_job(connection.id)
    end

    it 'acknowledges silently for unknown user ids' do
      deliver({ data: { user_id: '424242' } }.to_json)

      expect(response).to have_http_status(200)
      expect(Epsilon::X::ReceiveWorker).to_not have_enqueued_sidekiq_job(connection.id)
    end

    it 'ignores connections with receiving disabled' do
      connection.update!(receive_enabled: false)

      deliver({ data: { user_id: '9111222' } }.to_json)

      expect(response).to have_http_status(200)
      expect(Epsilon::X::ReceiveWorker).to_not have_enqueued_sidekiq_job(connection.id)
    end

    it 'acknowledges without triggering when the kill-switch is off' do
      body = { data: { user_id: '9111222' } }.to_json
      sig  = signature_for(body)

      ClimateControl.modify EPSILON_X_BRIDGE_ENABLED: nil do
        post api_epsilon_x_webhook_path, params: body, headers: { 'CONTENT_TYPE' => 'application/json', 'X-Twitter-Webhooks-Signature-OAuth2' => sig }
      end

      expect(response).to have_http_status(200)
      expect(Epsilon::X::ReceiveWorker).to_not have_enqueued_sidekiq_job(connection.id)
    end

    it 'tolerates an unparseable signed body' do
      # A JSON content-type with broken JSON is rejected by Rails' own param
      # parser (400) before reaching us; this exercises OUR fallback on the
      # raw body for any delivery Rails lets through.
      post api_epsilon_x_webhook_path,
           params: 'not json at all',
           headers: {
             'CONTENT_TYPE' => 'text/plain',
             'X-Twitter-Webhooks-Signature-OAuth2' => signature_for('not json at all'),
           }

      expect(response).to have_http_status(200)
    end
  end
end
