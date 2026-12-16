# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::FanOutOnWriteServiceExtension do
  subject { FanOutOnWriteService.new }

  let(:last_active_at) { Time.now.utc }
  let(:author)   { Fabricate(:user, current_sign_in_at: last_active_at).account }
  let(:follower) { Fabricate(:user, current_sign_in_at: last_active_at).account }

  let(:status) { Fabricate(:status, account: author, text: 'fresh post') }

  before do
    follower.follow!(author)
    allow(redis).to receive(:publish)
  end

  def home_feed_of(account)
    HomeFeed.new(account).get(10).map(&:id)
  end

  context 'when the status is held for AI moderation', :inline_jobs do
    before { Fabricate(:epsilon_ai_status_moderation, status: status, state: :pending_ai) }

    it 'skips the whole fan-out', :aggregate_failures do
      subject.call(status.reload)

      expect(home_feed_of(follower)).to_not include(status.id)
      expect(home_feed_of(author)).to_not include(status.id)
    end
  end

  context 'when the status is not held', :inline_jobs do
    it 'fans out to the author and followers', :aggregate_failures do
      subject.call(status)

      expect(home_feed_of(follower)).to include(status.id)
      expect(home_feed_of(author)).to include(status.id)
    end
  end
end
