# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::Categorization::PrecomputeFeedServiceExtension do
  subject { PrecomputeFeedService.new }

  let(:account) { Fabricate(:user).account }

  context 'when the account has category subscriptions' do
    let(:subscriptions) { Fabricate.times(2, :epsilon_category_subscription, account: account) }

    before { subscriptions }

    it 're-enqueues one backfill per subscribed category after the native rebuild' do
      subject.call(account)

      subscriptions.each do |subscription|
        expect(Epsilon::Categorization::SubscribeBackfillWorker)
          .to have_enqueued_sidekiq_job(account.id, subscription.category_master_id)
      end
    end

    it 'still enqueues the backfills when the native rebuild raises' do
      allow(FeedManager.instance).to receive(:populate_home).and_raise('rebuild failed')

      expect { subject.call(account) }.to raise_error('rebuild failed')

      subscriptions.each do |subscription|
        expect(Epsilon::Categorization::SubscribeBackfillWorker)
          .to have_enqueued_sidekiq_job(account.id, subscription.category_master_id)
      end
    end
  end

  context 'when the account has no category subscriptions' do
    it 'enqueues no backfill' do
      subject.call(account)

      expect(Epsilon::Categorization::SubscribeBackfillWorker).to_not have_enqueued_sidekiq_job
    end
  end
end
