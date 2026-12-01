# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::Bridge::DeleteWorker do
  subject(:worker) { described_class.new }

  let(:account) { Fabricate(:account) }
  let(:status)  { Fabricate(:status, account: account) }

  let(:linkedin_client)      { instance_double(Epsilon::Linkedin::Client, delete_post: true) }
  let!(:linkedin_connection) { Fabricate('Epsilon::LinkedinConnection', account: account, token_expires_at: 30.days.from_now) }
  let(:x_client)             { instance_double(Epsilon::X::Client, delete_tweet: { 'data' => { 'deleted' => true } }) }
  let!(:x_connection)        { Fabricate('Epsilon::XConnection', account: account, access_token: 'token', token_expires_at: 1.hour.from_now) }

  before do
    allow(Epsilon::Linkedin).to receive(:enabled?).and_return(true)
    allow(Epsilon::X).to receive(:enabled?).and_return(true)
    allow(Epsilon::Linkedin::Client).to receive(:new).and_return(linkedin_client)
    allow(Epsilon::X::Client).to receive(:new).and_return(x_client)
  end

  describe '#perform' do
    it 'deletes both bridged copies, clears the mappings and tracks the billed X deletion' do
      Fabricate('Epsilon::LinkedinPostLink', connection: linkedin_connection, direction: :sent, status: status, linkedin_post_urn: 'urn:li:share:9')
      Fabricate('Epsilon::XPostLink', connection: x_connection, direction: :sent, status: status, tweet_id: 777)

      worker.perform(status.id)

      expect(linkedin_client).to have_received(:delete_post).with('urn:li:share:9')
      expect(x_client).to have_received(:delete_tweet).with(777)
      expect(Epsilon::LinkedinPostLink.where(status_id: status.id)).to_not exist
      expect(Epsilon::XPostLink.where(status_id: status.id)).to_not exist
      expect(Epsilon::XOperationRollup.find_by(epsilon_x_connection_id: x_connection.id, day: Time.zone.today)).to have_attributes(deletes: 1)
    end

    it 'treats an already-deleted remote copy as success' do
      Fabricate('Epsilon::XPostLink', connection: x_connection, direction: :sent, status: status, tweet_id: 777)
      allow(x_client).to receive(:delete_tweet).and_raise(Epsilon::X::Client::ApiError.new(404, 'not found'))

      worker.perform(status.id)

      expect(Epsilon::XPostLink.where(status_id: status.id)).to_not exist
    end

    it 'never touches received mappings (imported posts have no bridged copy to delete)' do
      Fabricate('Epsilon::XPostLink', connection: x_connection, direction: :received, status: status, tweet_id: 888)

      worker.perform(status.id)

      expect(x_client).to_not have_received(:delete_tweet)
      expect(Epsilon::XPostLink.where(status_id: status.id)).to exist
    end
  end
end
