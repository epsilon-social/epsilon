# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::Linkedin::Client do
  subject(:client) { described_class.new('access-token') }

  let(:posts_endpoint)  { "#{described_class::API_BASE}/rest/posts" }
  let(:images_endpoint) { "#{described_class::API_BASE}/rest/images?action=initializeUpload" }

  describe '#create_post' do
    it 'sends visibility and content and returns the URN from x-restli-id' do
      stub = stub_request(:post, posts_endpoint)
        .with(
          headers: { 'LinkedIn-Version' => described_class::API_VERSION },
          body: hash_including(
            'visibility' => 'CONNECTIONS',
            'content' => { 'poll' => { 'question' => 'Q?', 'options' => [{ 'text' => 'A' }, { 'text' => 'B' }], 'settings' => { 'duration' => 'ONE_DAY' } } }
          )
        )
        .to_return(status: 201, headers: { 'x-restli-id' => 'urn:li:ugcPost:42' })

      urn = client.create_post(
        author_urn: 'urn:li:person:abc',
        text: 'Q?',
        visibility: 'CONNECTIONS',
        content: { poll: { question: 'Q?', options: [{ text: 'A' }, { text: 'B' }], settings: { duration: 'ONE_DAY' } } }
      )

      expect(stub).to have_been_requested
      expect(urn).to eq 'urn:li:ugcPost:42'
    end

    it 'omits the content key entirely for text-only posts' do
      stub = stub_request(:post, posts_endpoint)
        .with { |request| !JSON.parse(request.body).key?('content') }
        .to_return(status: 201, headers: { 'x-restli-id' => 'urn:li:share:1' })

      client.create_post(author_urn: 'urn:li:person:abc', text: 'hello')

      expect(stub).to have_been_requested
    end
  end

  describe '#upload_image' do
    it 'initializes the upload, PUTs the binary and returns the image URN' do
      stub_request(:post, images_endpoint)
        .with(body: { initializeUploadRequest: { owner: 'urn:li:person:abc' } }.to_json)
        .to_return(status: 200, body: { value: { uploadUrl: 'https://upload.example.com/slot/1', image: 'urn:li:image:IMG9' } }.to_json)
      upload = stub_request(:put, 'https://upload.example.com/slot/1').to_return(status: 201)

      urn = client.upload_image(StringIO.new('binary'), owner_urn: 'urn:li:person:abc')

      expect(upload).to have_been_requested
      expect(urn).to eq 'urn:li:image:IMG9'
    end

    it 'raises when the binary upload fails' do
      stub_request(:post, images_endpoint)
        .to_return(status: 200, body: { value: { uploadUrl: 'https://upload.example.com/slot/1', image: 'urn:li:image:IMG9' } }.to_json)
      stub_request(:put, 'https://upload.example.com/slot/1').to_return(status: 500, body: 'boom')

      expect { client.upload_image(StringIO.new('binary'), owner_urn: 'urn:li:person:abc') }
        .to raise_error(described_class::ApiError)
    end
  end
end
