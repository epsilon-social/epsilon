# frozen_string_literal: true

module Epsilon
  module X
    # OAuth 2.0 Authorization Code + PKCE against X: authorize URL builder,
    # code-for-tokens exchange, best-effort revocation. The confidential
    # client credentials are the app's OAuth 2.0 Client ID/Secret
    # (EPSILON_X_CLIENT_ID / EPSILON_X_CLIENT_SECRET).
    class OAuthFlow
      AUTHORIZE_URL = 'https://x.com/i/oauth2/authorize'
      SCOPES = 'tweet.read tweet.write users.read media.write offline.access'

      class FlowError < StandardError; end

      class << self
        def authorize_url(redirect_uri:, state:, code_challenge:)
          query = {
            response_type: 'code',
            client_id: client_id,
            redirect_uri: redirect_uri,
            scope: SCOPES,
            state: state,
            code_challenge: code_challenge,
            code_challenge_method: 'S256',
          }

          "#{AUTHORIZE_URL}?#{query.to_query}"
        end

        # Returns the token payload (access_token, refresh_token, expires_in).
        def exchange_code(code:, redirect_uri:, code_verifier:)
          response = token_request(
            grant_type: 'authorization_code',
            code: code,
            redirect_uri: redirect_uri,
            code_verifier: code_verifier,
            client_id: client_id
          )

          raise FlowError, "code exchange failed (HTTP #{response.code}): #{response.body.to_s.truncate(200)}" unless response.status.success?

          JSON.parse(response.body.to_s)
        end

        # Best effort: a failed revocation must never block unlinking (the
        # token dies on its own within 2 hours anyway).
        def revoke(token)
          return if token.blank?

          http.basic_auth(user: client_id, pass: client_secret)
            .post("#{Client::API_BASE}/2/oauth2/revoke", form: { token: token, token_type_hint: 'access_token', client_id: client_id })
        rescue HTTP::Error => e
          Rails.logger.warn("[EPSILON X] Token revocation failed: #{e.message}")
        end

        private

        def token_request(form)
          http.basic_auth(user: client_id, pass: client_secret)
            .post("#{Client::API_BASE}/2/oauth2/token", form: form)
        end

        def http
          HTTP.timeout(connect: 10, read: 30)
        end

        def client_id
          ENV.fetch('EPSILON_X_CLIENT_ID')
        end

        def client_secret
          ENV.fetch('EPSILON_X_CLIENT_SECRET')
        end
      end
    end
  end
end
