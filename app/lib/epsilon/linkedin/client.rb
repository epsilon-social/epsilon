# frozen_string_literal: true

module Epsilon
  module Linkedin
    # Minimal LinkedIn client for the send side: identify the member
    # (OpenID userinfo) and create posts (versioned Posts API). Free API —
    # no billing concerns, only rate limits (150 posts/day/member).
    class Client
      API_BASE     = 'https://api.linkedin.com'
      # Monthly-versioned REST API; versions stay valid ~1 year, so this
      # default needs a yearly-ish bump (426 NONEXISTENT_VERSION = too old).
      # Env-overridable for a hotfix without redeploy.
      API_VERSION  = ENV.fetch('EPSILON_LINKEDIN_API_VERSION', '202610')
      OPEN_TIMEOUT = 10
      READ_TIMEOUT = 30

      class ApiError < StandardError
        attr_reader :http_status, :body

        def initialize(http_status, body)
          @http_status = http_status
          @body = body
          super("LinkedIn API error #{http_status}: #{body.to_s.truncate(300)}")
        end

        def unauthorized?
          [401, 403].include?(http_status)
        end
      end

      def initialize(access_token)
        @access_token = access_token
      end

      # OpenID userinfo: `sub` is the stable member id (urn:li:person:<sub>).
      def userinfo
        response = http.auth("Bearer #{@access_token}").get("#{API_BASE}/v2/userinfo")

        parse!(response)
      end

      # POST /rest/posts — returns the created post URN (x-restli-id header).
      def create_post(author_urn:, text:)
        response = http
          .auth("Bearer #{@access_token}")
          .headers('LinkedIn-Version' => API_VERSION, 'X-Restli-Protocol-Version' => '2.0.0')
          .post("#{API_BASE}/rest/posts", json: {
            author: author_urn,
            commentary: text,
            visibility: 'PUBLIC',
            distribution: { feedDistribution: 'MAIN_FEED', targetEntities: [], thirdPartyDistributionChannels: [] },
            lifecycleState: 'PUBLISHED',
            isReshareDisabledByAuthor: false,
          })

        raise ApiError.new(response.code, response.body.to_s) unless (200..299).cover?(response.code)

        response.headers['x-restli-id'].presence || response.headers['X-RestLi-Id'].presence
      end

      private

      def parse!(response)
        body = response.body.to_s

        raise ApiError.new(response.code, body) unless (200..299).cover?(response.code)

        body.present? ? JSON.parse(body) : {}
      end

      def http
        HTTP.timeout(connect: OPEN_TIMEOUT, read: READ_TIMEOUT)
      end
    end
  end
end
