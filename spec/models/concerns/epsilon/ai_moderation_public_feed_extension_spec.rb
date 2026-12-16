# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::AiModerationPublicFeedExtension do
  let(:author) { Fabricate(:account) }

  let!(:held_status)      { Fabricate(:status, account: author, text: 'held for moderation') }
  let!(:published_status) { Fabricate(:status, account: author, text: 'already published') }

  before do
    Fabricate(:epsilon_ai_status_moderation, status: held_status, state: :pending_ai)
    Fabricate(:epsilon_ai_status_moderation, status: published_status, state: :approved)
  end

  describe 'PublicFeed' do
    context 'with an anonymous viewer' do
      subject { PublicFeed.new(nil).get(20) }

      it 'excludes held statuses', :aggregate_failures do
        expect(subject).to include(published_status)
        expect(subject).to_not include(held_status)
      end
    end

    context 'with a regular viewer' do
      subject { PublicFeed.new(Fabricate(:user).account).get(20) }

      it 'excludes held statuses', :aggregate_failures do
        expect(subject).to include(published_status)
        expect(subject).to_not include(held_status)
      end
    end

    context 'with a staff viewer' do
      subject { PublicFeed.new(Fabricate(:user, role: UserRole.find_by(name: 'Moderator')).account).get(20) }

      it 'keeps held statuses visible' do
        expect(subject).to include(held_status)
      end
    end
  end

  describe 'TagFeed (inherits the filtered public scope)' do
    let(:tag) { Fabricate(:tag) }

    before do
      held_status.tags << tag
      published_status.tags << tag
    end

    context 'with an anonymous viewer' do
      subject { TagFeed.new(tag, nil).get(20) }

      it 'excludes held statuses', :aggregate_failures do
        expect(subject).to include(published_status)
        expect(subject).to_not include(held_status)
      end
    end

    context 'with a staff viewer' do
      subject { TagFeed.new(tag, Fabricate(:user, role: UserRole.find_by(name: 'Moderator')).account).get(20) }

      it 'keeps held statuses visible' do
        expect(subject).to include(held_status)
      end
    end
  end
end
