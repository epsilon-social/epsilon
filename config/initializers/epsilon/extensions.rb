# frozen_string_literal: true

Rails.application.config.to_prepare do
  Status.include(Epsilon::StatusExtension) if defined?(Status)

  PostStatusService.prepend(Epsilon::AiModerationPostStatusExtension) if defined?(PostStatusService)
  PostStatusService.prepend(Epsilon::Categorization::PostStatusExtension) if defined?(PostStatusService)
  # Bridge edit hook FIRST so it sits beneath the AI extension in the
  # lookup chain: a held re-moderated edit must not propagate before
  # approval (the moderation worker enqueues the propagation on release).
  UpdateStatusService.prepend(Epsilon::BridgeUpdateStatusExtension) if defined?(UpdateStatusService)
  UpdateStatusService.prepend(Epsilon::AiModerationUpdateStatusExtension) if defined?(UpdateStatusService)
  RemoveStatusService.prepend(Epsilon::BridgeRemoveStatusExtension) if defined?(RemoveStatusService)

  REST::StatusSerializer.include(Epsilon::StatusSerializerExtension) if defined?(REST::StatusSerializer)
  InitialStateSerializer.include(Epsilon::InitialStateBridgesExtension) if defined?(InitialStateSerializer)
  REST::AccountSerializer.include(Epsilon::AccountSerializerExtension) if defined?(REST::AccountSerializer)

  User.include(Epsilon::UserBadgeExtension) if defined?(User)
  User.include(Epsilon::UserSearchIndexExtension) if defined?(User)

  Account.include(Epsilon::UsernameNormalizationExtension) if defined?(Account)

  AccountFilter.prepend(Epsilon::AccountFilterExtension) if defined?(AccountFilter)

  Admin::AccountsController.prepend(Epsilon::AccountReviewsAdminExtension) if defined?(Admin::AccountsController)

  DateOfBirthInput.prepend(Epsilon::DateOfBirthInputExtension) if defined?(DateOfBirthInput)

  if defined?(AccountSearchService)
    AccountSearchService::QueryBuilder.prepend(Epsilon::AccountSearchRankingExtension::QueryBuilder)
    AccountSearchService::FullQueryBuilder.prepend(Epsilon::AccountSearchRankingExtension::FullQueryBuilder)
  end

  NotifyService.prepend(Epsilon::NotifyServiceExtension) if defined?(NotifyService)
  FanOutOnWriteService.prepend(Epsilon::FanOutOnWriteServiceExtension) if defined?(FanOutOnWriteService)

  # Read-path guards: keep statuses held for AI moderation (pending_ai) out of
  # every surface a regular user can read. FanOutOnWriteServiceExtension only
  # holds the pushed feeds; these cover the DB-backed ones.
  PublicFeed.prepend(Epsilon::AiModerationPublicFeedExtension) if defined?(PublicFeed)
  Feed.prepend(Epsilon::AiModerationFeedExtension) if defined?(Feed)
  AccountStatusesFilter.prepend(Epsilon::AiModerationAccountStatusesFilterExtension) if defined?(AccountStatusesFilter)
  FeedManager.prepend(Epsilon::AiModerationFeedManagerExtension) if defined?(FeedManager)
  StatusPolicy.prepend(Epsilon::AiModerationStatusPolicyExtension) if defined?(StatusPolicy)
  AccountsController.prepend(Epsilon::AiModerationAccountsControllerExtension) if defined?(AccountsController)
  Api::OEmbedController.prepend(Epsilon::AiModerationOEmbedControllerExtension) if defined?(Api::OEmbedController)
  ActivityPub::CollectionsController.prepend(Epsilon::AiModerationCollectionsControllerExtension) if defined?(ActivityPub::CollectionsController)
  Api::V1::Statuses::QuotesController.prepend(Epsilon::AiModerationQuotesControllerExtension) if defined?(Api::V1::Statuses::QuotesController)
  Trends::Statuses::Query.prepend(Epsilon::AiModerationTrendsQueryExtension) if defined?(Trends::Statuses::Query)
  FollowService.prepend(Epsilon::Categorization::FollowServiceExtension) if defined?(FollowService)
  PrecomputeFeedService.prepend(Epsilon::Categorization::PrecomputeFeedServiceExtension) if defined?(PrecomputeFeedService)
  UnmergeWorker.prepend(Epsilon::Categorization::UnmergeWorkerExtension) if defined?(UnmergeWorker)
  ActivityPub::DistributionWorker.prepend(Epsilon::ActivityPubDistributionWorkerExtension) if defined?(ActivityPub::DistributionWorker)

  # Curated feeds: keep the media of published curated items cached (they
  # outlive the remote-media retention period by design).
  Vacuum::MediaAttachmentsVacuum.prepend(Epsilon::CurationMediaVacuumExtension) if defined?(Vacuum::MediaAttachmentsVacuum)

  # Google Play verification bots read the raw HTML of the declared legal
  # URLs (/terms-of-service for child safety standards, /privacy-policy for
  # the store listing): serve their content in a <noscript> block.
  TermsOfServiceController.include(Epsilon::CrawlableTermsOfServiceExtension) if defined?(TermsOfServiceController)
  PrivacyController.include(Epsilon::CrawlablePrivacyPolicyExtension) if defined?(PrivacyController)

  # Server rules exist for the in-app report categories and /about, but must
  # not add a redundant acceptance page to the sign-up funnel (the mandatory
  # terms checkbox already covers them).
  Auth::RegistrationsController.prepend(Epsilon::SkipRulesInterstitialExtension) if defined?(Auth::RegistrationsController)

  # API sign-ups are a bot-only channel here (every official app signs up
  # through the web form in a webview): refuse them unless the OAuth app is
  # explicitly allowlisted via EPSILON_SIGNUP_APP_IDS.
  Api::V1::AccountsController.prepend(Epsilon::ApiRegistrationGateExtension) if defined?(Api::V1::AccountsController)
end
