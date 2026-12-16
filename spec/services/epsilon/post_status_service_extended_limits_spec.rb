# frozen_string_literal: true

require 'rails_helper'

# Locks the extended composition limits (core constants raised by Epsilon:
# 500 -> 9000 characters, 4 -> 10 media attachments, 4 -> 10 poll options)
# through the real posting path, so an upstream merge resetting a constant
# fails loudly here.
RSpec.describe PostStatusService do
  subject { described_class.new }

  let(:account) { Fabricate(:user).account }

  describe 'status length (9000 characters)' do
    it 'accepts a status at exactly 9000 characters' do
      status = subject.call(account, text: 'a' * 9_000)

      expect(status).to be_persisted
    end

    it 'rejects a status at 9001 characters' do
      expect { subject.call(account, text: 'a' * 9_001) }
        .to raise_error(ActiveRecord::RecordInvalid)
    end
  end

  describe 'media attachments (10 per status)' do
    def media_ids(count)
      Array.new(count) { Fabricate(:media_attachment, account: account, status_id: nil).id }
    end

    it 'accepts a status with exactly 10 attachments' do
      status = subject.call(account, text: 'with media', media_ids: media_ids(10))

      expect(status.media_attachments.size).to eq 10
    end

    it 'rejects a status with 11 attachments' do
      expect { subject.call(account, text: 'with media', media_ids: media_ids(11)) }
        .to raise_error(Mastodon::ValidationError)
    end
  end

  describe 'poll options (10 per poll)' do
    def options(count)
      Array.new(count) { |i| "Option #{i}" }
    end

    it 'accepts a poll with exactly 10 options' do
      status = subject.call(account, text: 'big poll', poll: { options: options(10), expires_in: 1.day.to_i })

      expect(status.preloadable_poll.options.size).to eq 10
    end

    it 'rejects a poll with 11 options' do
      expect { subject.call(account, text: 'big poll', poll: { options: options(11), expires_in: 1.day.to_i }) }
        .to raise_error(ActiveRecord::RecordInvalid)
    end
  end
end
