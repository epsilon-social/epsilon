# frozen_string_literal: true

module Epsilon
  module X
    # CRC challenges and delivery signatures of the X Activity API webhook.
    # Both are HMAC-SHA256 keyed with the app's OAuth 2.0 client secret —
    # NOT the bearer token (the documented classic mistake).
    class WebhookSignature
      HEADER        = 'X-Twitter-Webhooks-Signature-OAuth2'
      LEGACY_HEADER = 'X-Twitter-Webhooks-Signature'
      PREFIX        = 'sha256='

      class << self
        # GET ?crc_token=… → {"response_token": "sha256=<base64 hmac>"}.
        # X re-runs this check at unannounced intervals: stateless on purpose.
        def crc_response_token(crc_token)
          PREFIX + digest(crc_token)
        end

        # Deliveries are signed over the RAW request body (never re-serialize
        # the JSON before checking) and compared in constant time.
        def valid?(raw_body, signature)
          return false if signature.blank?

          ActiveSupport::SecurityUtils.secure_compare(PREFIX + digest(raw_body), signature.to_s)
        end

        private

        def digest(message)
          Base64.strict_encode64(OpenSSL::HMAC.digest('SHA256', ENV.fetch('EPSILON_X_CLIENT_SECRET'), message.to_s))
        end
      end
    end
  end
end
