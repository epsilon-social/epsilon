# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::DelayedFanOutWorker do
  subject { described_class.new }

  let(:service) { instance_double(FanOutOnWriteService, call: nil) }

  before { allow(FanOutOnWriteService).to receive(:new).and_return(service) }

  it 'fans the status out with symbolized options' do
    status = Fabricate(:status)

    subject.perform(status.id, 'update' => true)

    expect(service).to have_received(:call).with(status, update: true)
  end

  it 'does nothing when the status is gone' do
    subject.perform(-1)

    expect(service).to_not have_received(:call)
  end
end
