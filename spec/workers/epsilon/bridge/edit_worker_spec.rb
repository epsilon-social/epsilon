# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::Bridge::EditWorker do
  subject(:worker) { described_class.new }

  let(:account)     { Fabricate(:account) }
  let(:status)      { Fabricate(:status, account: account, text: 'Texte édité') }
  let(:client)      { instance_double(Epsilon::Linkedin::Client, update_post_commentary: true) }
  let!(:connection) { Fabricate('Epsilon::LinkedinConnection', account: account, token_expires_at: 30.days.from_now) }
  let!(:link) do
    Fabricate('Epsilon::LinkedinPostLink', connection: connection, direction: :sent, status: status, linkedin_post_urn: 'urn:li:share:77')
  end

  before do
    allow(Epsilon::Linkedin).to receive(:enabled?).and_return(true)
    allow(Epsilon::Linkedin::Client).to receive(:new).and_return(client)
  end

  describe '#perform' do
    it 'propagates the edited text to the mapped LinkedIn post' do
      worker.perform(status.id)

      expect(client).to have_received(:update_post_commentary).with('urn:li:share:77', 'Texte édité')
    end

    it 'skips poll posts (LinkedIn forbids editing them)' do
      link.update!(poll: true)

      worker.perform(status.id)

      expect(client).to_not have_received(:update_post_commentary)
    end

    it 'does nothing without a sent mapping' do
      link.destroy!

      worker.perform(status.id)

      expect(client).to_not have_received(:update_post_commentary)
    end

    it 'forgets the mapping when the LinkedIn copy was deleted by the user (404)' do
      allow(client).to receive(:update_post_commentary).and_raise(Epsilon::Linkedin::Client::ApiError.new(404, 'gone'))

      worker.perform(status.id)

      expect(Epsilon::LinkedinPostLink.exists?(link.id)).to be false
    end

    it 'disables the connection on 401' do
      allow(client).to receive(:update_post_commentary).and_raise(Epsilon::Linkedin::Client::ApiError.new(401, 'expired'))

      worker.perform(status.id)

      expect(connection.reload.status_error?).to be true
    end

    it 'skips connections that are not active' do
      connection.update!(status: :error)

      worker.perform(status.id)

      expect(client).to_not have_received(:update_post_commentary)
    end
  end
end
