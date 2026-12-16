# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Epsilon : badges preload on account lists' do
  let(:target) { Fabricate(:account) }
  let(:badge)  { Fabricate('Epsilon::Badge') }

  def add_badged_followers(count)
    Fabricate.times(count, :account).each do |follower|
      Epsilon::AccountBadge.create!(account: follower, badge: badge)
      follower.follow!(target)
    end
  end

  def queries_for_followers_request
    queries = 0
    counter = lambda do |_name, _start, _finish, _id, payload|
      queries += 1 unless payload[:name] == 'SCHEMA' || payload[:cached]
    end

    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
      get "/api/v1/accounts/#{target.id}/followers"
    end

    expect(response).to have_http_status(200)
    queries
  end

  it 'does not add one query per badged account (badges preloaded)', :aggregate_failures do
    add_badged_followers(2)
    queries_for_followers_request # warm request-independent caches

    baseline = queries_for_followers_request
    expect(response.parsed_body.size).to eq 2

    add_badged_followers(3)
    grown = queries_for_followers_request
    expect(response.parsed_body.size).to eq 5

    expect(grown).to eq baseline
  end
end
