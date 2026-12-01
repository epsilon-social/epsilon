# frozen_string_literal: true

module Epsilon
  module X
    # App-only bearer requests to the X management endpoints (webhook
    # registration, activity subscriptions). Kept apart from Client, which
    # is user-context: these calls act for the app, not for a linked user.
    module AppApi
      module_function

      def request(method, path, json: nil)
        options  = json ? { json: json } : {}
        response = HTTP.timeout(connect: 10, read: 30)
          .auth("Bearer #{ENV.fetch('EPSILON_X_APP_BEARER')}")
          .request(method, "#{Client::API_BASE}#{path}", options)
        body = response.body.to_s

        raise Client::ApiError.new(response.code, body) unless (200..299).cover?(response.code)

        body.present? ? JSON.parse(body) : {}
      end
    end
  end
end
