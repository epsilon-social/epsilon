# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::Bridge::Quota do
  subject(:quota) { described_class.new }

  let(:account) { Fabricate(:account) }

  describe 'unified counting' do
    before { Fabricate('Epsilon::BridgeAccessGrant', account: account, send_daily_cap: 3, receive_daily_cap: 2) }

    it 'counts a post once even when several bridges track it' do
      quota.track_sent!(account.id, 42)
      quota.track_sent!(account.id, 42) # the other bridge, or a retry

      expect(quota.sent_today(account.id)).to eq 1
    end

    it 'blocks at the grant cap' do
      3.times { |i| quota.track_sent!(account.id, i) }

      expect(quota.over_send_cap?(account.id)).to be true
    end

    it 'lets an already-counted post through a full quota' do
      3.times { |i| quota.track_sent!(account.id, i) }

      expect(quota.over_send_cap?(account.id, member: 2)).to be false
      expect(quota.over_send_cap?(account.id, member: 99)).to be true
    end

    it 'tracks receive independently from send' do
      quota.track_received!(account.id, 'tweet-1')

      expect(quota.received_today(account.id)).to eq 1
      expect(quota.sent_today(account.id)).to eq 0
      expect(quota.over_receive_cap?(account.id)).to be false
    end
  end

  describe 'without a grant (revoked mid-flight)' do
    it 'caps everything at zero' do
      expect(quota.send_cap(account.id)).to eq 0
      expect(quota.over_send_cap?(account.id)).to be true
      expect(quota.over_receive_cap?(account.id)).to be true
    end
  end
end
