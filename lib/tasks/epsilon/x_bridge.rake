# frozen_string_literal: true

# Chapter-1 POC helpers for the X bridge. The test connection authenticates
# with static OAuth 1.0a keys (EPSILON_X_TEST_* env vars); there is no OAuth
# flow nor UI at this stage.
namespace :epsilon do
  namespace :x do
    desc 'Link a local account to the env-configured X test account (USERNAME= required; X_USER_ID=/X_USERNAME= auto-resolved via the API when omitted)'
    task link_test_account: :environment do
      username = ENV.fetch('USERNAME')

      %w(EPSILON_X_TEST_API_KEY EPSILON_X_TEST_API_SECRET EPSILON_X_TEST_ACCESS_TOKEN EPSILON_X_TEST_ACCESS_SECRET).each do |key|
        abort "Missing env #{key}" if ENV[key].blank?
      end

      account = Account.find_local(username)
      abort "No local account @#{username}" if account.nil?

      x_user_id  = ENV.fetch('X_USER_ID', nil)
      x_username = ENV.fetch('X_USERNAME', nil)

      if x_user_id.blank? || x_username.blank?
        puts 'Resolving the X account behind the credentials (GET /2/users/me)…'
        me = Epsilon::X::Client.new(
          consumer_key: ENV.fetch('EPSILON_X_TEST_API_KEY'),
          consumer_secret: ENV.fetch('EPSILON_X_TEST_API_SECRET'),
          token: ENV.fetch('EPSILON_X_TEST_ACCESS_TOKEN'),
          token_secret: ENV.fetch('EPSILON_X_TEST_ACCESS_SECRET')
        ).me
        x_user_id  = me.dig('data', 'id')
        x_username = me.dig('data', 'username')
        abort 'Could not resolve the X account from the credentials' if x_user_id.blank?
      end

      Epsilon::XAccessGrant.find_or_create_by!(account: account)

      connection = Epsilon::XConnection.create!(
        account: account,
        x_user_id: x_user_id,
        x_username: x_username,
        send_enabled: true,
        receive_enabled: true,
        status: :active
      )

      connection.refresh_profile!(me) if defined?(me) && me.present?

      premium_note = connection.premium? ? ' [premium: 25k chars, no truncation]' : ''
      puts "Linked @#{username} <-> @#{x_username} (connection ##{connection.id})#{premium_note}"
      puts 'Reminder: the receive cursor initializes on the first poll, without any backfill.'
    end

    desc 'Show bridge connections, counters and today\'s billed operations'
    task status: :environment do
      budget = Epsilon::X::Budget.new

      puts "Bridge enabled: #{Epsilon::X.enabled?}"
      puts "Global ops cap: #{Epsilon::X::Budget::GLOBAL_DAILY_OPS_CAP}/day"
      puts

      Epsilon::XConnection.find_each do |connection|
        puts "##{connection.id} @#{connection.account.username} <-> @#{connection.x_username} " \
             "[#{connection.status}] send=#{connection.send_enabled} recv=#{connection.receive_enabled} " \
             "cursor=#{connection.last_received_tweet_id.inspect} " \
             "sent_today=#{budget.sent_today(connection)}/#{connection.send_daily_cap} " \
             "received_today=#{budget.received_today(connection)}/#{connection.receive_daily_cap}"
        puts "   last_error: #{connection.last_error}" if connection.last_error.present?
      end
    end
  end
end
