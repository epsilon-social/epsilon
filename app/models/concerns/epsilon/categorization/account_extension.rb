# frozen_string_literal: true

module Epsilon::Categorization::AccountExtension
  extend ActiveSupport::Concern

  included do
    has_many :category_votes, class_name: 'Epsilon::Categorization::CategoryVote', dependent: :destroy
    has_many :epsilon_account_category_assignments, class_name: 'Epsilon::Categorization::AccountCategoryAssignment', dependent: :destroy
    has_many :epsilon_assigned_categories, through: :epsilon_account_category_assignments, source: :category_master

    has_many :category_subscriptions, class_name: 'Epsilon::Categorization::CategorySubscription', dependent: :destroy
    has_many :subscribed_categories, through: :category_subscriptions, source: :category_master

    has_one :epsilon_feed_language_preference, class_name: 'Epsilon::Categorization::FeedLanguagePreference', dependent: :destroy
  end
end
