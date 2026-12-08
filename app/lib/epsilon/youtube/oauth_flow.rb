# frozen_string_literal: true

module Epsilon
  module Youtube
    # Google OAuth, used ONLY to prove channel ownership at link time:
    # youtube.readonly scope, one channels.list call, then the token is
    # discarded (the video feed runs on the free WebSub hub). No PKCE
    # (confidential client with a secret).
    class OAuthFlow
      AUTHORIZE_URL = 'https://accounts.google.com/o/oauth2/v2/auth'
      TOKEN_URL     = 'https://oauth2.googleapis.com/token'
      CHANNELS_URL  = 'https://www.googleapis.com/youtube/v3/channels'
      SCOPE         = 'https://www.googleapis.com/auth/youtube.readonly'

      class FlowError < StandardError; end

      class << self
        def authorize_url(redirect_uri:, state:)
          query = {
            client_id: client_id,
            redirect_uri: redirect_uri,
            response_type: 'code',
            scope: SCOPE,
            state: state,
            access_type: 'online',
            prompt: 'consent',
          }

          "#{AUTHORIZE_URL}?#{query.to_query}"
        end

        # Returns the list of channels the Google account owns:
        # [{ id:, title: }, …] — the ownership proof.
        def owned_channels(code:, redirect_uri:)
          token = exchange_code(code: code, redirect_uri: redirect_uri)
          list_channels(token)
        end

        private

        def exchange_code(code:, redirect_uri:)
          response = http.post(TOKEN_URL, form: {
            code: code,
            client_id: client_id,
            client_secret: client_secret,
            redirect_uri: redirect_uri,
            grant_type: 'authorization_code',
          })

          raise FlowError, "token exchange failed (HTTP #{response.code}): #{response.body.to_s.truncate(300)}" unless response.status.success?

          JSON.parse(response.body.to_s)['access_token'].presence || raise(FlowError, 'no access token in token response')
        end

        def list_channels(access_token)
          response = http.auth("Bearer #{access_token}")
            .get(CHANNELS_URL, params: { part: 'snippet', mine: 'true', maxResults: 50 })

          raise FlowError, "channels.list failed (HTTP #{response.code}): #{response.body.to_s.truncate(300)}" unless response.status.success?

          (JSON.parse(response.body.to_s)['items'] || []).map do |item|
            { id: item['id'], title: item.dig('snippet', 'title').to_s }
          end
        end

        def http
          HTTP.timeout(connect: 10, read: 30)
        end

        def client_id
          ENV.fetch('EPSILON_YOUTUBE_CLIENT_ID')
        end

        def client_secret
          ENV.fetch('EPSILON_YOUTUBE_CLIENT_SECRET')
        end
      end
    end
  end
end
