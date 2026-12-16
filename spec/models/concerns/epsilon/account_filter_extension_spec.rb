# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::AccountFilterExtension do
  # The instance actor (id -99) is seeded in every environment. Its exclusion
  # lives in the AccountFilter base scope, but relation merging replaces
  # same-column conditions, so every epsilon scope carrying accounts.id
  # conditions must re-anchor the guard itself.
  let!(:instance_actor) { Account.representative }
  let!(:account)        { Fabricate(:user).account }

  def filtered(params)
    AccountFilter.new(params).results
  end

  it 'keeps the instance actor out of the active status filter (admin API default)', :aggregate_failures do
    results = filtered(origin: 'local', status: 'active')

    expect(results).to include(account)
    expect(results).to_not include(instance_actor)
  end

  it 'keeps the instance actor out of the unreviewed accounts filter', :aggregate_failures do
    results = filtered(epsilon_review_status: 'none')

    expect(results).to include(account)
    expect(results).to_not include(instance_actor)
  end

  it 'keeps the instance actor out of a review status filter', :aggregate_failures do
    Epsilon::AccountReview.create!(account: account, status: :review)

    results = filtered(epsilon_review_status: 'review')

    expect(results).to include(account)
    expect(results).to_not include(instance_actor)
  end
end
