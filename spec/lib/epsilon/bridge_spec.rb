# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::Bridge do
  describe '.origin_of' do
    let(:account) { Fabricate(:account) }
    let(:status)  { Fabricate(:status, account: account) }

    it 'is native for a post without mappings' do
      expect(described_class.origin_of(status)).to eq 'native'
    end

    it 'is x for a post imported from X' do
      Fabricate('Epsilon::XPostLink', direction: :received, status: status)

      expect(described_class.origin_of(status)).to eq 'x'
    end

    it 'is linkedin for a post imported from LinkedIn' do
      Fabricate('Epsilon::LinkedinPostLink', direction: :received, status: status)

      expect(described_class.origin_of(status)).to eq 'linkedin'
    end

    it 'stays native for a post we SENT to a platform (sent mapping is not an origin)' do
      Fabricate('Epsilon::XPostLink', direction: :sent, status: status)

      expect(described_class.origin_of(status)).to eq 'native'
    end
  end
end
