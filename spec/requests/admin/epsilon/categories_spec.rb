# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Admin Epsilon Categories' do
  let(:category) { Fabricate(:epsilon_category_master) }

  context 'when not signed in' do
    it 'forbids the category page and every account management endpoint' do
      get admin_epsilon_category_path(category)
      expect(response).to have_http_status(403)

      post assign_account_admin_epsilon_category_path(category), params: { acct: 'alice' }
      expect(response).to have_http_status(403)

      delete remove_account_admin_epsilon_category_path(category, account_id: 1)
      expect(response).to have_http_status(403)

      post import_accounts_csv_admin_epsilon_category_path(category)
      expect(response).to have_http_status(403)

      post import_assignments_csv_admin_epsilon_categories_path
      expect(response).to have_http_status(403)
    end
  end

  context 'when signed in without the manage_taxonomies permission' do
    let(:user_role) { Fabricate(:user_role, permissions: UserRole::Flags::NONE) }

    before { sign_in Fabricate(:user, role: user_role) }

    it 'returns http forbidden on the category page' do
      get admin_epsilon_category_path(category)

      expect(response).to have_http_status(403)
    end

    it 'does not create an assignment' do
      Fabricate(:account, username: 'alice')

      expect { post assign_account_admin_epsilon_category_path(category), params: { acct: 'alice' } }
        .to_not change(Epsilon::Categorization::AccountCategoryAssignment, :count)

      expect(response).to have_http_status(403)
    end
  end
end
