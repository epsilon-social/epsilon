# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::X::Client do
  describe 'auth modes' do
    it 'sends a Bearer header in OAuth 2.0 mode' do
      stub = stub_request(:post, "#{described_class::API_BASE}/2/tweets")
        .with(headers: { 'Authorization' => 'Bearer user-token' })
        .to_return(status: 201, body: { data: { id: '1' } }.to_json)

      described_class.new(bearer: 'user-token').create_tweet(text: 'hello')

      expect(stub).to have_been_requested
    end

    it 'signs with OAuth 1.0a when given consumer credentials' do
      stub = stub_request(:post, "#{described_class::API_BASE}/2/tweets")
        .with(headers: { 'Authorization' => /\AOAuth oauth_consumer_key="ck"/ })
        .to_return(status: 201, body: { data: { id: '1' } }.to_json)

      described_class.new(consumer_key: 'ck', consumer_secret: 'cs', token: 't', token_secret: 'ts')
        .create_tweet(text: 'hello')

      expect(stub).to have_been_requested
    end
  end

  describe 'error mapping' do
    it 'raises ApiError with the HTTP status on failure' do
      stub_request(:post, "#{described_class::API_BASE}/2/tweets").to_return(status: 429, body: 'rate limited')

      expect { described_class.new(bearer: 't').create_tweet(text: 'x') }
        .to raise_error(described_class::ApiError) { |error| expect(error.http_status).to eq 429 }
    end
  end
end
