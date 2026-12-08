# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'YouTube WebSub webhook endpoint' do
  let!(:connection) { Fabricate('Epsilon::YoutubeConnection', channel_id: 'UC_test_channel') }

  around do |example|
    ClimateControl.modify EPSILON_YOUTUBE_BRIDGE_ENABLED: 'true', EPSILON_YOUTUBE_WEBSUB_SECRET: 'websub-secret' do
      example.run
    end
  end

  def atom(video_id: 'VID123', channel_id: 'UC_test_channel', title: 'Ma vidéo')
    <<~XML
      <feed xmlns:yt="http://www.youtube.com/xml/schemas/2015">
        <entry><yt:videoId>#{video_id}</yt:videoId><yt:channelId>#{channel_id}</yt:channelId><title>#{title}</title></entry>
      </feed>
    XML
  end

  def signature_for(body)
    "sha1=#{OpenSSL::HMAC.hexdigest('SHA1', 'websub-secret', body)}"
  end

  describe 'GET (hub challenge)' do
    it 'echoes the challenge to confirm the subscription' do
      get api_epsilon_youtube_webhook_path, params: { 'hub.challenge' => 'echo-me', 'hub.mode' => 'subscribe' }

      expect(response).to have_http_status(200)
      expect(response.body).to eq 'echo-me'
    end
  end

  describe 'POST (Atom notification)' do
    it 'enqueues the import for a signed notification matching a channel' do
      body = atom

      post api_epsilon_youtube_webhook_path, params: body, headers: { 'CONTENT_TYPE' => 'application/atom+xml', 'X-Hub-Signature' => signature_for(body) }

      expect(response).to have_http_status(200)
      expect(Epsilon::Youtube::ReceiveWorker).to have_enqueued_sidekiq_job(connection.id, 'VID123', 'Ma vidéo')
    end

    it 'rejects an unsigned notification without enqueuing' do
      body = atom

      post api_epsilon_youtube_webhook_path, params: body, headers: { 'CONTENT_TYPE' => 'application/atom+xml', 'X-Hub-Signature' => 'sha1=forged' }

      expect(response).to have_http_status(401)
      expect(Epsilon::Youtube::ReceiveWorker).to_not have_enqueued_sidekiq_job(connection.id, 'VID123', 'Ma vidéo')
    end

    it 'acknowledges silently for an unknown channel' do
      body = atom(channel_id: 'UC_someone_else')

      post api_epsilon_youtube_webhook_path, params: body, headers: { 'CONTENT_TYPE' => 'application/atom+xml', 'X-Hub-Signature' => signature_for(body) }

      expect(response).to have_http_status(200)
    end
  end
end
