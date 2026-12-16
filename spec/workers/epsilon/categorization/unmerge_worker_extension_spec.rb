# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::Categorization::UnmergeWorkerExtension do
  subject { UnmergeWorker.new }

  let(:unfollowed) { Fabricate(:account) }
  let(:receiver)   { Fabricate(:user).account }

  context 'when the receiver has category subscriptions' do
    let(:subscription) { Fabricate(:epsilon_category_subscription, account: receiver) }

    before { subscription }

    it 're-enqueues the category backfill after a home unmerge' do
      subject.perform(unfollowed.id, receiver.id, 'home')

      expect(Epsilon::Categorization::SubscribeBackfillWorker)
        .to have_enqueued_sidekiq_job(receiver.id, subscription.category_master_id)
    end

    it 'does not enqueue a backfill on a list unmerge' do
      list = Fabricate(:list, account: receiver)

      subject.perform(unfollowed.id, list.id, 'list')

      expect(Epsilon::Categorization::SubscribeBackfillWorker).to_not have_enqueued_sidekiq_job
    end
  end

  context 'when the receiver has no category subscriptions' do
    it 'enqueues no backfill' do
      subject.perform(unfollowed.id, receiver.id, 'home')

      expect(Epsilon::Categorization::SubscribeBackfillWorker).to_not have_enqueued_sidekiq_job
    end
  end
end
