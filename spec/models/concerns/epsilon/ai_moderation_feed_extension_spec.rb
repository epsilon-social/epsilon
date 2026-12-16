# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::AiModerationFeedExtension do
  let(:author)   { Fabricate(:account) }
  let(:receiver) { Fabricate(:account) }

  let!(:held_status)      { Fabricate(:status, account: author, text: 'held for moderation') }
  let!(:published_status) { Fabricate(:status, account: author, text: 'already published') }

  before do
    Fabricate(:epsilon_ai_status_moderation, status: held_status, state: :pending_ai)
    Fabricate(:epsilon_ai_status_moderation, status: published_status, state: :approved)
  end

  def seed_feed(key, *statuses)
    statuses.each { |status| redis.zadd(key, status.id, status.id) }
  end

  describe 'HomeFeed#get' do
    subject { HomeFeed.new(receiver).get(10) }

    it 'filters held ids already present in the zset', :aggregate_failures do
      seed_feed(FeedManager.instance.key(:home, receiver.id), held_status, published_status)

      expect(subject).to include(published_status)
      expect(subject).to_not include(held_status)
    end

    it 'filters a boost whose target went back to pending_ai' do
      boost = Fabricate(:status, reblog: published_status)
      seed_feed(FeedManager.instance.key(:home, receiver.id), boost)
      Epsilon::AiStatusModeration.find_by(status_id: published_status.id).update!(state: :pending_ai)

      expect(subject).to_not include(boost)
    end
  end

  describe 'ListFeed#get' do
    subject { ListFeed.new(list).get(10) }

    let(:list) { Fabricate(:list, account: receiver) }

    it 'filters held ids already present in the zset', :aggregate_failures do
      seed_feed(FeedManager.instance.key(:list, list.id), held_status, published_status)

      expect(subject).to include(published_status)
      expect(subject).to_not include(held_status)
    end
  end
end
