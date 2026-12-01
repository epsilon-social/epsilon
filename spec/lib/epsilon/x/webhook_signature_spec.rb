# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::X::WebhookSignature do
  around do |example|
    ClimateControl.modify EPSILON_X_CLIENT_SECRET: 'client-secret' do
      example.run
    end
  end

  def hmac(message)
    "sha256=#{Base64.strict_encode64(OpenSSL::HMAC.digest('SHA256', 'client-secret', message))}"
  end

  describe '.crc_response_token' do
    it 'returns the base64 HMAC-SHA256 of the token keyed with the client secret' do
      expect(described_class.crc_response_token('challenge')).to eq hmac('challenge')
    end
  end

  describe '.valid?' do
    it 'accepts a signature computed over the exact raw body' do
      expect(described_class.valid?('{"a":1}', hmac('{"a":1}'))).to be true
    end

    it 'rejects a signature computed over a different body' do
      expect(described_class.valid?('{"a":2}', hmac('{"a":1}'))).to be false
    end

    it 'rejects a blank signature' do
      expect(described_class.valid?('{"a":1}', nil)).to be false
      expect(described_class.valid?('{"a":1}', '')).to be false
    end

    it 'rejects a signature keyed with another secret' do
      forged = "sha256=#{Base64.strict_encode64(OpenSSL::HMAC.digest('SHA256', 'wrong', '{"a":1}'))}"

      expect(described_class.valid?('{"a":1}', forged)).to be false
    end
  end
end
