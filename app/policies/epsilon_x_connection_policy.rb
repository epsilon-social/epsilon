# frozen_string_literal: true

# X bridge admin surface: tester access grants and linked connections.
# Account-management territory, hence manage_users.
class EpsilonXConnectionPolicy < ApplicationPolicy
  def index?
    role.can?(:manage_users)
  end

  def show?
    role.can?(:manage_users)
  end

  def create?
    role.can?(:manage_users)
  end

  def update?
    role.can?(:manage_users)
  end

  def destroy?
    role.can?(:manage_users)
  end
end
