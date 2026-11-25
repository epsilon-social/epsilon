# frozen_string_literal: true

module Epsilon
  module X
    # Keeps a connection's OAuth 2.0 access token usable: X access tokens
    # expire after 2 hours, so any bridge call may hit a stale one.
    #
    # The refresh is guarded by a per-connection Redis lock because X refresh
    # tokens are SINGLE-USE: two workers refreshing concurrently would have
    # the second invalidate the pair the first just obtained, bricking the
    # connection. After acquiring the lock we reload and re-check staleness —
    # the other process may already have done the work.
    class TokenRefresher
      include Redisable
      include Lockable

      REFRESH_MARGIN = 5.minutes

      class RefreshError < StandardError; end

      def initialize(connection)
        @connection = connection
      end

      # Returns an access token guaranteed valid for at least REFRESH_MARGIN.
      def fresh_token!
        return @connection.access_token unless stale?

        with_redis_lock("epsilon:x:token_refresh:#{@connection.id}", autorelease: 1.minute) do
          @connection.reload
          refresh! if stale?
        end

        @connection.access_token
      end

      private

      def stale?
        @connection.token_expires_at.nil? || @connection.token_expires_at < REFRESH_MARGIN.from_now
      end

      def refresh!
        response = HTTP.timeout(connect: 10, read: 30)
          .basic_auth(user: client_id, pass: ENV.fetch('EPSILON_X_CLIENT_SECRET'))
          .post("#{Client::API_BASE}/2/oauth2/token", form: {
            grant_type: 'refresh_token',
            refresh_token: @connection.refresh_token,
            client_id: client_id,
          })

        payload = parse(response.body.to_s)

        if response.status.success?
          @connection.update!(
            access_token: payload['access_token'],
            # X rotates the refresh token on every use; keep the old one only
            # if the response omits it.
            refresh_token: payload['refresh_token'].presence || @connection.refresh_token,
            token_expires_at: payload['expires_in'].to_i.seconds.from_now
          )
        elsif response.code == 400 && payload['error'] == 'invalid_grant'
          # Revoked on the X side (or a consumed refresh token): the user must
          # re-link. Workers skip non-active connections from the next run.
          @connection.update!(status: :revoked, last_error: 'OAuth refresh rejected (invalid_grant) — re-link needed')
          raise RefreshError, "connection ##{@connection.id} revoked by X"
        else
          raise RefreshError, "token refresh failed (HTTP #{response.code}): #{response.body.to_s.truncate(200)}"
        end
      end

      def client_id
        ENV.fetch('EPSILON_X_CLIENT_ID')
      end

      def parse(body)
        JSON.parse(body)
      rescue JSON::ParserError
        {}
      end
    end
  end
end
