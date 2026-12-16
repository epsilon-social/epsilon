# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::BadgePolicy do
  subject { described_class }

  let(:admin)        { Fabricate(:admin_user).account }
  let(:report_staff) { Fabricate(:user, role: Fabricate(:user_role, permissions: UserRole::FLAGS[:manage_reports])).account }
  let(:john)         { Fabricate(:account) }

  permissions :index?, :show?, :create?, :update?, :destroy? do
    it 'grants users who can manage users' do
      expect(subject).to permit(admin, Epsilon::Badge)
    end

    it 'denies staff without manage_users' do
      expect(subject).to_not permit(report_staff, Epsilon::Badge)
    end

    it 'denies regular users' do
      expect(subject).to_not permit(john, Epsilon::Badge)
    end
  end
end
