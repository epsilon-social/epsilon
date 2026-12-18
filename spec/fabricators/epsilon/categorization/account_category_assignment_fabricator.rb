# frozen_string_literal: true

Fabricator(:epsilon_account_category_assignment, class_name: 'Epsilon::Categorization::AccountCategoryAssignment') do
  account
  category_master(fabricator: :epsilon_category_master)
end
