# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::AiModerationFeedManagerExtension do
  subject { FeedManager.instance }

  let(:author)   { Fabricate(:account, username: 'alice') }
  let(:receiver) { Fabricate(:account, username: 'bob') }

  let!(:held_status)      { Fabricate(:status, account: author, text: 'held for moderation') }
  let!(:published_status) { Fabricate(:status, account: author, text: 'already published') }

  before do
    Fabricate(:follow, account: receiver, target_account: author)
    Fabricate(:epsilon_ai_status_moderation, status: held_status, state: :pending_ai)
    Fabricate(:epsilon_ai_status_moderation, status: published_status, state: :approved)

    # The after_create_commit moderation trigger caches a default (unmoderated)
    # association on the in-memory instances; reload so pending_ai? reads the
    # fabricated states, as runtime callers do with fresh instances.
    held_status.reload
    published_status.reload
  end

  describe '#filter? on the home timeline' do
    it 'filters a held status' do
      expect(subject.filter?(:home, held_status, receiver)).to be true
    end

    it 'does not filter a released status' do
      expect(subject.filter?(:home, published_status, receiver)).to be false
    end

    it 'filters a boost whose target went back to pending_ai' do
      booster = Fabricate(:account, username: 'jeff')
      Fabricate(:follow, account: receiver, target_account: booster)
      boost = Fabricate(:status, account: booster, reblog: published_status)
      Epsilon::AiStatusModeration.find_by(status_id: published_status.id).update!(state: :pending_ai)

      expect(subject.filter?(:home, boost.reload, receiver)).to be true
    end
  end

  describe '#filter? on a list timeline' do
    let(:list) { Fabricate(:list, account: receiver) }

    before { Fabricate(:list_account, list: list, account: author) }

    it 'filters a held status' do
      expect(subject.filter?(:list, held_status, list)).to be true
    end

    it 'does not filter a released status' do
      expect(subject.filter?(:list, published_status, list)).to be false
    end
  end
end
