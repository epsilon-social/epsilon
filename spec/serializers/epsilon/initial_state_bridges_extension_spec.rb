# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::InitialStateBridgesExtension do
  let(:user) { Fabricate(:user) }

  def payload_for(account)
    presenter = InitialStatePresenter.new(settings: {}, push_subscription: nil, current_account: account, token: nil)
    ActiveModelSerializers::SerializableResource.new(presenter, serializer: InitialStateSerializer, scope: account&.user, scope_name: :current_user).as_json[:epsilon_bridges]
  end

  around do |example|
    ClimateControl.modify EPSILON_X_BRIDGE_ENABLED: 'true', EPSILON_LINKEDIN_BRIDGE_ENABLED: 'true' do
      example.run
    end
  end

  it 'exposes unlinked state and the platform limits' do
    payload = payload_for(user.account)

    expect(payload[:x]).to eq(linked: false)
    expect(payload[:linkedin]).to eq(linked: false)
    expect(payload[:limits][:x][:text_max]).to eq 280
    expect(payload[:limits][:linkedin][:images_max]).to eq 20
  end

  it 'exposes link state, sending and premium for a linked account' do
    Fabricate('Epsilon::XConnection', account: user.account, send_enabled: true, x_verified_type: 'blue')

    payload = payload_for(user.account)

    expect(payload[:x]).to eq(linked: true, sending: true, premium: true)
  end

  it 'reports sending false when the native origin is opted out' do
    Fabricate('Epsilon::XConnection', account: user.account, send_enabled: true, accepted_origins: %w(youtube))

    payload = payload_for(user.account)

    expect(payload[:x][:sending]).to be false
  end
end
