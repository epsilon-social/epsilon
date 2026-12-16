# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::Categorization::FollowServiceExtension do
  subject { FollowService.new }

  let(:source) { Fabricate(:user).account }
  let(:target) { Fabricate(:account) }

  context 'when a user who follows nobody has no category subscriptions' do
    it 'marks the home feed as partial (native regeneration screen)' do
      subject.call(source, target)

      expect(HomeFeed.new(source).regenerating?).to be true
    end
  end

  context 'when a user who follows nobody has a category subscription' do
    before { Fabricate(:epsilon_category_subscription, account: source) }

    it 'does not mark the already-populated home feed as partial' do
      subject.call(source, target)

      expect(HomeFeed.new(source).regenerating?).to be false
    end
  end

  context 'when a user who already follows someone has no category subscriptions' do
    before { Fabricate(:follow, account: source) }

    it 'does not mark the home feed as partial (native behavior preserved)' do
      subject.call(source, target)

      expect(HomeFeed.new(source).regenerating?).to be false
    end
  end
end
