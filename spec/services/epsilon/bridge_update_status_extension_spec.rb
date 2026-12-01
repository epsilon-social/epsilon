# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::BridgeUpdateStatusExtension do
  let(:account) { Fabricate(:account) }
  let(:status)  { Fabricate(:status, account: account, text: 'Original') }

  context 'with a bridged status (sent LinkedIn mapping)' do
    before do
      Fabricate('Epsilon::LinkedinPostLink', direction: :sent, status: status)
    end

    it 'enqueues the edit propagation when an edit broadcasts' do
      UpdateStatusService.new.call(status, account.id, text: 'Nouveau texte')

      expect(Epsilon::Bridge::EditWorker).to have_enqueued_sidekiq_job(status.id)
    end

    it 'enqueues the delete propagation when the status is removed' do
      RemoveStatusService.new.call(status)

      expect(Epsilon::Bridge::DeleteWorker).to have_enqueued_sidekiq_job(status.id)
    end
  end

  context 'with an unbridged status' do
    it 'enqueues nothing on edit' do
      UpdateStatusService.new.call(status, account.id, text: 'Nouveau texte')

      expect(Epsilon::Bridge::EditWorker).to_not have_enqueued_sidekiq_job(status.id)
    end

    it 'enqueues nothing on removal' do
      RemoveStatusService.new.call(status)

      expect(Epsilon::Bridge::DeleteWorker).to_not have_enqueued_sidekiq_job(status.id)
    end
  end
end
