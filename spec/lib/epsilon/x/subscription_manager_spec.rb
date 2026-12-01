# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::X::SubscriptionManager do
  subject { described_class }

  let(:connection) { Fabricate('Epsilon::XConnection', x_user_id: 9_333_444) }
  let(:subscriptions_endpoint) { "#{Epsilon::X::Client::API_BASE}/2/activity/subscriptions" }

  around do |example|
    ClimateControl.modify EPSILON_X_BRIDGE_ENABLED: 'true', EPSILON_X_APP_BEARER: 'app-bearer' do
      example.run
    end
  end

  before do
    Epsilon::XSetting.put!(Epsilon::XSetting::WEBHOOK_ID_KEY, 'wh-1')
  end

  describe '.subscribe!' do
    it 'creates a post.create subscription and stores its id' do
      stub = stub_request(:post, subscriptions_endpoint)
        .with(body: hash_including('event_type' => 'post.create', 'filter' => { 'user_id' => '9333444' }, 'webhook_id' => 'wh-1'))
        .to_return(status: 200, body: { data: { id: 'sub-1' } }.to_json)

      expect(subject.subscribe!(connection)).to be true
      expect(stub).to have_been_requested
      expect(connection.reload.x_subscription_id).to eq 'sub-1'
      expect(connection.webhook_subscribed_at).to_not be_nil
    end

    it 'resolves the id from the list when the create response omits it (observed shape)' do
      stub_request(:post, subscriptions_endpoint).to_return(status: 200, body: { data: { subscribed: true } }.to_json)
      stub_request(:get, subscriptions_endpoint).to_return(
        status: 200,
        body: { data: [{ 'event_type' => 'post.create', 'filter' => { 'user_id' => '9333444' }, 'subscription_id' => 'sub-list-1' }] }.to_json
      )

      expect(subject.subscribe!(connection)).to be true
      expect(connection.reload.x_subscription_id).to eq 'sub-list-1'
    end

    it 'self-heals when the create fails but the subscription already exists remotely' do
      stub_request(:post, subscriptions_endpoint).to_return(status: 409, body: 'duplicate')
      stub_request(:get, subscriptions_endpoint).to_return(
        status: 200,
        body: { data: [{ 'event_type' => 'post.create', 'filter' => { 'user_id' => '9333444' }, 'subscription_id' => 'sub-dup' }] }.to_json
      )

      expect(subject.subscribe!(connection)).to be true
      expect(connection.reload.x_subscription_id).to eq 'sub-dup'
    end

    it 'is a no-op when the connection is already subscribed' do
      connection.update!(x_subscription_id: 'sub-1')

      expect(subject.subscribe!(connection)).to be true
      expect(a_request(:post, subscriptions_endpoint)).to_not have_been_made
    end

    it 'is a silent no-op when no webhook is registered' do
      Epsilon::XSetting.forget!(Epsilon::XSetting::WEBHOOK_ID_KEY)

      expect(subject.subscribe!(connection)).to be false
      expect(a_request(:post, subscriptions_endpoint)).to_not have_been_made
    end

    it 'logs and returns false when both the create and the list lookup fail' do
      stub_request(:post, subscriptions_endpoint).to_return(status: 500, body: 'boom')
      stub_request(:get, subscriptions_endpoint).to_return(status: 500, body: 'boom')

      expect(subject.subscribe!(connection)).to be false
      expect(connection.reload.x_subscription_id).to be_nil
    end
  end

  describe '.unsubscribe!' do
    before { connection.update!(x_subscription_id: 'sub-1', webhook_subscribed_at: Time.current) }

    it 'deletes the subscription and clears the local fields' do
      stub_request(:delete, "#{subscriptions_endpoint}/sub-1").to_return(status: 200, body: '')

      expect(subject.unsubscribe!(connection)).to be true
      expect(connection.reload.x_subscription_id).to be_nil
      expect(connection.webhook_subscribed_at).to be_nil
    end

    it 'treats a 404 as already unsubscribed and cleans up locally' do
      stub_request(:delete, "#{subscriptions_endpoint}/sub-1").to_return(status: 404, body: '')

      expect(subject.unsubscribe!(connection)).to be true
      expect(connection.reload.x_subscription_id).to be_nil
    end

    it 'keeps the local state on other API errors' do
      stub_request(:delete, "#{subscriptions_endpoint}/sub-1").to_return(status: 500, body: 'boom')

      expect(subject.unsubscribe!(connection)).to be false
      expect(connection.reload.x_subscription_id).to eq 'sub-1'
    end
  end

  describe '.sync!' do
    it 'subscribes an active receiving connection' do
      stub_request(:post, subscriptions_endpoint).to_return(status: 200, body: { data: { id: 'sub-9' } }.to_json)

      subject.sync!(connection)

      expect(connection.reload.x_subscription_id).to eq 'sub-9'
    end

    it 'unsubscribes when receiving is disabled' do
      connection.update!(receive_enabled: false, x_subscription_id: 'sub-1')
      stub_request(:delete, "#{subscriptions_endpoint}/sub-1").to_return(status: 200, body: '')

      subject.sync!(connection)

      expect(connection.reload.x_subscription_id).to be_nil
    end
  end
end
