# frozen_string_literal: true

require 'openssl'
require 'securerandom'

module Epsilon
  module X
    # OAuth 1.0a HMAC-SHA1 request signing (RFC 5849), implemented locally to
    # avoid pulling a gem for ~40 lines. Used by the chapter-1 POC credentials;
    # chapter 2 (per-user OAuth 2.0 bearer tokens) will bypass it entirely.
    #
    # Note: only oauth_* parameters and the query string are signed. This is
    # the correct behaviour for JSON and multipart bodies (RFC 5849 §3.4.1.3.1
    # only includes form-urlencoded bodies, which we never send).
    class OAuthSignature
      def initialize(consumer_key:, consumer_secret:, token:, token_secret:)
        @consumer_key    = consumer_key
        @consumer_secret = consumer_secret
        @token           = token
        @token_secret    = token_secret
      end

      # Returns the value for the Authorization header.
      def header(method, url, query_params = {})
        oauth_params = {
          'oauth_consumer_key' => @consumer_key,
          'oauth_nonce' => SecureRandom.hex(16),
          'oauth_signature_method' => 'HMAC-SHA1',
          'oauth_timestamp' => Time.now.to_i.to_s,
          'oauth_token' => @token,
          'oauth_version' => '1.0',
        }

        all_params = oauth_params.merge(query_params.transform_keys(&:to_s).transform_values(&:to_s))
        base       = signature_base(method, url, all_params)
        signature  = sign(base)

        rendered = oauth_params.merge('oauth_signature' => signature).sort.map do |key, value|
          "#{encode(key)}=\"#{encode(value)}\""
        end

        "OAuth #{rendered.join(', ')}"
      end

      private

      def signature_base(method, url, params)
        normalized = params.sort.map { |key, value| "#{encode(key)}=#{encode(value)}" }.join('&')
        [method.to_s.upcase, encode(url), encode(normalized)].join('&')
      end

      def sign(base)
        key = "#{encode(@consumer_secret)}&#{encode(@token_secret)}"
        Base64.strict_encode64(OpenSSL::HMAC.digest('SHA1', key, base))
      end

      # RFC 3986 unreserved characters only (stricter than CGI.escape).
      def encode(value)
        ERB::Util.url_encode(value.to_s)
      end
    end
  end
end
