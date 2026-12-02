# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::Bridge::Burst do
  subject(:burst) { described_class.new }

  let(:account) { Fabricate(:account) }
  let(:mail)    { instance_double(ActionMailer::MessageDelivery, deliver_later: true) }
  let(:mailer)  { instance_double(Epsilon::BridgeMailer, connection_frozen: mail, connection_frozen_admin: mail) }

  before do
    Fabricate(:user, account: account)
    Fabricate(:user, role: UserRole.find_by(name: 'Admin'))
    allow(Epsilon::BridgeMailer).to receive(:with).and_return(mailer)
  end

  describe '#track!' do
    it 'does not freeze below the rate limit' do
      described_class::SEND_LIMIT.times { burst.track!(:sent, account.id) }

      expect(burst.frozen?(account.id)).to be false
    end

    it 'freezes the account and emails the user and the admins when the rate is crossed' do
      (described_class::SEND_LIMIT + 1).times { burst.track!(:sent, account.id) }

      expect(burst.frozen?(account.id)).to be true
      expect(mailer).to have_received(:connection_frozen).with('sent')
      expect(mailer).to have_received(:connection_frozen_admin).with(account, 'sent')
    end

    it 'emails only once per freeze, even if the burst continues' do
      (described_class::SEND_LIMIT + 5).times { burst.track!(:sent, account.id) }

      expect(mailer).to have_received(:connection_frozen).once
    end
  end

  describe '#unfreeze!' do
    it 'lifts the freeze early' do
      (described_class::SEND_LIMIT + 1).times { burst.track!(:sent, account.id) }
      burst.unfreeze!(account.id)

      expect(burst.frozen?(account.id)).to be false
    end
  end

  describe 'quota integration' do
    before { Fabricate('Epsilon::BridgeAccessGrant', account: account, send_daily_cap: 1000) }

    it 'counts a post once across bridges (two bridges, one burst unit)' do
      quota = Epsilon::Bridge::Quota.new
      described_class::SEND_LIMIT.times { |i| 2.times { quota.track_sent!(account.id, i) } }

      expect(burst.frozen?(account.id)).to be false
    end
  end
end
