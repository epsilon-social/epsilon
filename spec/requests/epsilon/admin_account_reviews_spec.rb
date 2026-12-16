# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Epsilon : account reviews on the admin accounts index' do
  before { sign_in Fabricate(:admin_user) }

  let!(:reviewed_account)   { Fabricate(:user, account: Fabricate(:account, username: 'reviewed_one')).account }
  let!(:unreviewed_account) { Fabricate(:user, account: Fabricate(:account, username: 'plain_one')).account }

  let!(:review) { Epsilon::AccountReview.create!(account: reviewed_account, status: :review) }

  describe 'review badge rendering (epsilon_account_reviews helper)' do
    it 'shows the review status badge next to the reviewed account only', :aggregate_failures do
      get '/admin/accounts'

      expect(response).to have_http_status(200)
      expect(response.body).to include('reviewed_one')
      expect(response.body).to include("epsilon-account-review__badge--#{review.status}")
      expect(response.body).to include(I18n.t("admin.epsilon.account_reviews.statuses.#{review.status}"))
    end
  end

  describe 'the epsilon_review_status filter' do
    it 'keeps only accounts with the requested review status', :aggregate_failures do
      get '/admin/accounts', params: { epsilon_review_status: 'review' }

      expect(response.body).to include('reviewed_one')
      expect(response.body).to_not include('plain_one')
    end

    it 'keeps only unreviewed accounts with the special "none" value', :aggregate_failures do
      get '/admin/accounts', params: { epsilon_review_status: 'none' }

      expect(response.body).to include('plain_one')
      expect(response.body).to_not include('reviewed_one')
    end

    it 'returns no accounts for an unknown value', :aggregate_failures do
      get '/admin/accounts', params: { epsilon_review_status: 'bogus' }

      expect(response).to have_http_status(200)
      expect(response.body).to_not include('reviewed_one')
      expect(response.body).to_not include('plain_one')
    end
  end

  describe 'the tightened "active" status filter' do
    it 'hides signups still awaiting approval or email confirmation', :aggregate_failures do
      # Mirror production sign-ups: in the suite's default open mode,
      # set_approved would force `approved: true` at creation.
      Setting.registrations_mode = 'approved'
      Fabricate(:user, approved: false, account: Fabricate(:account, username: 'pending_signup'))
      Fabricate(:user, confirmed_at: nil, account: Fabricate(:account, username: 'unconfirmed_signup'))

      get '/admin/accounts', params: { status: 'active' }

      expect(response.body).to include('plain_one')
      expect(response.body).to_not include('pending_signup')
      expect(response.body).to_not include('unconfirmed_signup')
    end
  end

  describe 'engagement orders' do
    it 'orders by follower count with order=followers', :aggregate_failures do
      Fabricate(:account).follow!(unreviewed_account)

      get '/admin/accounts', params: { order: 'followers' }

      expect(response).to have_http_status(200)
      expect(response.body.index('plain_one')).to be < response.body.index('reviewed_one')
    end
  end
end
