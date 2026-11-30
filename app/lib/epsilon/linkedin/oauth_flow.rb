# frozen_string_literal: true

module Epsilon
  module Linkedin
    # LinkedIn 3-legged OAuth (app 1, "Share on LinkedIn" + "Sign In with
    # LinkedIn"). No PKCE on LinkedIn: state + confidential client secret.
    # No revocation endpoint either: unlinking deletes our copy, the user
    # removes the app from their LinkedIn settings if they want.
    class OAuthFlow
      AUTHORIZE_URL = 'https://www.linkedin.com/oauth/v2/authorization'
      TOKEN_URL     = 'https://www.linkedin.com/oauth/v2/accessToken'
      SCOPES        = 'openid profile w_member_social'

      class FlowError < StandardError; end

      class << self
        def authorize_url(redirect_uri:, state:)
          query = {
            response_type: 'code',
            client_id: client_id,
            redirect_uri: redirect_uri,
            scope: SCOPES,
            state: state,
          }

          "#{AUTHORIZE_URL}?#{query.to_query}"
        end

        # Returns the token payload (access_token, expires_in ~60 days).
        def exchange_code(code:, redirect_uri:)
          response = HTTP.timeout(connect: 10, read: 30).post(TOKEN_URL, form: {
            grant_type: 'authorization_code',
            code: code,
            redirect_uri: redirect_uri,
            client_id: client_id,
            client_secret: ENV.fetch('EPSILON_LINKEDIN_CLIENT_SECRET'),
          })

          raise FlowError, "code exchange failed (HTTP #{response.code}): #{response.body.to_s.truncate(200)}" unless response.status.success?

          JSON.parse(response.body.to_s)
        end

        private

        def client_id
          ENV.fetch('EPSILON_LINKEDIN_CLIENT_ID')
        end
      end
    end
  end
end
