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
