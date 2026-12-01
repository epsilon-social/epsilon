# frozen_string_literal: true

namespace :epsilon do
  namespace :x do
    namespace :webhook do
      desc 'Register the XAA webhook URL (URL=https://…/api/epsilon/x/webhook)'
      task register: :environment do
        url  = ENV.fetch('URL')
        data = Epsilon::X::WebhookRegistrar.register!(url)

        puts "Webhook ##{data['id']} registered (valid=#{data['valid']}) -> #{data['url']}"
      end

      desc 'Show webhook state and subscription coverage'
      task status: :environment do
        hooks = Epsilon::X::WebhookRegistrar.list

        if hooks.empty?
          puts 'No webhook registered on X.'
        else
          hooks.each { |hook| puts "##{hook['id']} #{hook['url']} valid=#{hook['valid']}" }
        end

        puts "Stored id: #{Epsilon::X::WebhookRegistrar.webhook_id.inspect}"

        receivable = Epsilon::XConnection.receivable
        puts "Receivable connections: #{receivable.count}, subscribed: #{receivable.where.not(x_subscription_id: nil).count}"
      end

      desc 'Subscribe every receivable connection missing a subscription'
      task reconcile: :environment do
        Epsilon::XConnection.receivable.where(x_subscription_id: nil).find_each do |connection|
          subscribed = Epsilon::X::SubscriptionManager.subscribe!(connection)

          puts "##{connection.id} @#{connection.x_username}: #{subscribed ? 'subscribed' : 'FAILED (see logs)'}"
        end
      end

      desc 'Ask X to re-run the CRC validation (after an outage)'
      task revalidate: :environment do
        Epsilon::X::WebhookRegistrar.revalidate!

        puts 'Revalidation requested.'
      end

      desc 'Delete the webhook registration'
      task delete: :environment do
        Epsilon::X::WebhookRegistrar.delete!

        puts 'Webhook deleted.'
      end
    end
  end
end

namespace :epsilon do
  namespace :x do
    desc 'Monthly ledger vs X invoice reconciliation (run against the console Usage page)'
    task billing_check: :environment do
      rollups = Epsilon::XOperationRollup.for_month(Time.zone.today)
      totals  = Epsilon::XOperationRollup::TARIFFS_USD.keys.index_with { |field| rollups.sum(field) }
      cost    = totals.sum { |field, count| count * Epsilon::XOperationRollup::TARIFFS_USD[field] }

      puts "Month #{Time.zone.today.strftime('%Y-%m')}"
      totals.each do |field, count|
        puts format('  %<field>-16s %<count>6d  x $%<tariff>.3f', field: field, count: count, tariff: Epsilon::XOperationRollup::TARIFFS_USD[field])
      end
      puts format('Expected invoice:            $%<cost>.2f', cost: cost)
      puts format('If webhooks became billed:   $%<cost>.2f', cost: cost + (totals[:webhook_events] * 0.005))
      puts 'Compare with the console Usage total. A gap matching the second line'
      puts 'means X activated webhook billing -> flip TARIFFS_USD[:webhook_events] to 0.005.'
    end
  end
end
