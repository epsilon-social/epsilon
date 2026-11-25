# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::XConnection do
  describe 'scopes' do
    let!(:connection) { Fabricate('Epsilon::XConnection') }

    it 'includes active connections of accounts in good standing' do
      expect(described_class.sendable).to include connection
      expect(described_class.receivable).to include connection
    end

    it 'excludes suspended (banned) accounts from both directions' do
      connection.account.suspend!

      expect(described_class.sendable).to_not include connection
      expect(described_class.receivable).to_not include connection
    end

    it 'excludes revoked connections' do
      connection.update!(status: :revoked)

      expect(described_class.sendable).to_not include connection
      expect(described_class.receivable).to_not include connection
    end
  end
end
