# frozen_string_literal: true

module Epsilon
  module X
    # App-level XAA webhook registration (one URL per app). The webhook
    # id/url live in epsilon_x_settings; driven by the epsilon:x:webhook:*
    # rake tasks, never from request-time code.
    class WebhookRegistrar
      class << self
        def register!(url)
          data = AppApi.request(:post, '/2/webhooks', json: { url: url }).fetch('data')

          XSetting.put!(XSetting::WEBHOOK_ID_KEY, data['id'])
          XSetting.put!(XSetting::WEBHOOK_URL_KEY, data['url'])

          data
        end

        def list
          AppApi.request(:get, '/2/webhooks')['data'] || []
        end

        # Asks X to re-run the CRC and re-enable deliveries after an outage
        # flagged the webhook invalid.
        def revalidate!
          AppApi.request(:put, "/2/webhooks/#{webhook_id!}")
        end

        def delete!
          AppApi.request(:delete, "/2/webhooks/#{webhook_id!}")

          XSetting.forget!(XSetting::WEBHOOK_ID_KEY)
          XSetting.forget!(XSetting::WEBHOOK_URL_KEY)
        end

        def webhook_id
          XSetting.value_for(XSetting::WEBHOOK_ID_KEY)
        end

        def configured?
          webhook_id.present?
        end

        private

        def webhook_id!
          webhook_id.presence || raise(ArgumentError, 'no webhook registered (run epsilon:x:webhook:register)')
        end
      end
    end
  end
end
