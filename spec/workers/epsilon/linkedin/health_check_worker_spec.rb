# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::Linkedin::HealthCheckWorker do
  subject(:worker) { described_class.new }

  let(:client)      { instance_double(Epsilon::Linkedin::Client) }
  let!(:connection) { Fabricate('Epsilon::LinkedinConnection', token_expires_at: 30.days.from_now) }

  before do
    allow(Epsilon::Linkedin).to receive(:enabled?).and_return(true)
    allow(Epsilon::Linkedin::Client).to receive(:new).and_return(client)
  end

  describe '#perform' do
    it 'leaves a healthy connection untouched' do
      allow(client).to receive(:userinfo).and_return({ 'sub' => 'abc' })

      worker.perform(connection.id)

      expect(connection.reload.status_active?).to be true
    end

    it 'flags a connection revoked on the LinkedIn side' do
      allow(client).to receive(:userinfo).and_raise(Epsilon::Linkedin::Client::ApiError.new(401, 'revoked'))

      worker.perform(connection.id)

      expect(connection.reload.status_error?).to be true
      expect(connection.last_error).to include('revoked on LinkedIn side')
    end

    it 'skips locally-expired tokens (already handled by expiry)' do
      connection.update!(token_expires_at: 1.hour.ago)

      worker.perform(connection.id)

      expect(client).to_not have_received(:userinfo) if client.respond_to?(:userinfo)
      expect(connection.reload.status_active?).to be true
    end

    it 're-raises non-auth errors (worth a retry)' do
      allow(client).to receive(:userinfo).and_raise(Epsilon::Linkedin::Client::ApiError.new(500, 'boom'))

      expect { worker.perform(connection.id) }.to raise_error(Epsilon::Linkedin::Client::ApiError)
      expect(connection.reload.status_active?).to be true
    end
  end

  describe Epsilon::Linkedin::HealthCheckScheduler do
    it 'enqueues one check per active connection' do
      revoked = Fabricate('Epsilon::LinkedinConnection', status: :error)

      described_class.new.perform

      expect(described_class.module_parent::HealthCheckWorker).to have_enqueued_sidekiq_job(connection.id)
      expect(described_class.module_parent::HealthCheckWorker).to_not have_enqueued_sidekiq_job(revoked.id)
    end
  end
end
