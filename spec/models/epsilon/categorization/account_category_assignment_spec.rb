# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::Categorization::AccountCategoryAssignment do
  it 'is valid with an account and a category' do
    expect(Fabricate.build(:epsilon_account_category_assignment)).to be_valid
  end

  it 'belongs to an account and a category' do
    assignment = Fabricate(:epsilon_account_category_assignment)

    expect(assignment.account).to be_present
    expect(assignment.category_master).to be_present
  end

  it 'rejects a duplicate category on the same account' do
    assignment = Fabricate(:epsilon_account_category_assignment)
    duplicate = Fabricate.build(:epsilon_account_category_assignment, account: assignment.account, category_master: assignment.category_master)

    expect(duplicate).to_not be_valid
  end

  it 'allows several categories on the same account' do
    assignment = Fabricate(:epsilon_account_category_assignment)
    other = Fabricate.build(:epsilon_account_category_assignment, account: assignment.account)

    expect(other).to be_valid
  end
end
