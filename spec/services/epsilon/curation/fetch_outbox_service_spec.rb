# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::Curation::FetchOutboxService do
  subject { described_class.new }

  let(:outbox_url) { 'https://remote.example/users/alice/outbox' }

  let(:account) do
    Fabricate(
      :account,
      domain: 'remote.example',
      uri: 'https://remote.example/users/alice',
      outbox_url: outbox_url
    )
  end

  let(:items) { [] }

  let(:payload) do
    {
      '@context': 'https://www.w3.org/ns/activitystreams',
      type: 'OrderedCollection',
      id: outbox_url,
      orderedItems: items,
    }.deep_stringify_keys
  end

  let(:fetcher) { instance_double(ActivityPub::FetchRemoteStatusService, call: Fabricate(:status)) }

  before do
    allow(ActivityPub::FetchRemoteStatusService).to receive(:new).and_return(fetcher)
    stub_request(:get, outbox_url).to_return(status: 200, body: payload.to_json, headers: { 'Content-Type': 'application/activity+json' })
  end

  def create_item(uri)
    { 'type' => 'Create', 'object' => uri }
  end

  describe 'guards' do
    it 'does not touch the outbox of a suspended account' do
      account.suspend!

      subject.call(account)

      expect(a_request(:get, outbox_url)).to_not have_been_made
    end

    it 'does nothing without an outbox URL' do
      account.update!(outbox_url: '')

      subject.call(account)

      expect(fetcher).to_not have_received(:call)
    end

    it 'does nothing for a local account' do
      subject.call(Fabricate(:account))

      expect(fetcher).to_not have_received(:call)
    end
  end

  describe 'item processing' do
    context 'with a mixed outbox' do
      let(:items) do
        [
          create_item('https://remote.example/statuses/1'),
          { 'type' => 'Announce', 'object' => 'https://remote.example/statuses/2' },
          create_item('https://elsewhere.example/statuses/3'),
          create_item("https://#{Rails.configuration.x.local_domain}/users/bob/statuses/4"),
        ]
      end

      it 'imports Create activities from the account host only', :aggregate_failures do
        subject.call(account)

        expect(fetcher).to have_received(:call).once
        expect(fetcher).to have_received(:call).with('https://remote.example/statuses/1', hash_including(expected_actor_uri: account.uri))
      end
    end

    context 'with more items than the import cap' do
      let(:items) do
        Array.new(described_class::MAX_STATUSES + 5) { |i| create_item("https://remote.example/statuses/#{i}") }
      end

      it 'stops importing at MAX_STATUSES' do
        subject.call(account)

        expect(fetcher).to have_received(:call).exactly(described_class::MAX_STATUSES).times
      end
    end
  end
end
