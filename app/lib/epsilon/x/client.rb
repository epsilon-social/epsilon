# frozen_string_literal: true

module Epsilon
  module X
    # Minimal X API v2 client for the bridge: create tweets, list a user's
    # recent tweets, upload images. Raises ApiError on any non-2xx response so
    # workers can decide between retry, park and duplicate-as-success.
    class Client
      # Env-overridable so local testing can point at a mock server.
      API_BASE = ENV.fetch('EPSILON_X_API_BASE', 'https://api.x.com')
      OPEN_TIMEOUT = 10
      READ_TIMEOUT = 30

      class ApiError < StandardError
        attr_reader :http_status, :body

        def initialize(http_status, body)
          @http_status = http_status
          @body = body
          super("X API error #{http_status}: #{body.to_s.truncate(300)}")
        end

        def duplicate_content?
          http_status == 403 && body.to_s.downcase.include?('duplicate')
        end

        def unauthorized?
          http_status == 401
        end
      end

      # Two auth modes:
      # - OAuth 2.0 user-context bearer (chapter 2+): Client.new(bearer: token)
      # - OAuth 1.0a static keys (chapter-1 POC):     Client.new(consumer_key:, ...)
      def initialize(credentials)
        if credentials[:bearer]
          @bearer = credentials.fetch(:bearer)
        else
          @signature = OAuthSignature.new(**credentials)
        end
      end

      # POST /2/tweets — the billed write: 0.015 $, or 0.20 $ when the text
      # carries a URL (links are forwarded by product decision; the daily caps
      # bound the cost). poll: { options: [..], duration_minutes: n } creates
      # a real X poll (mutually exclusive with media, which matches Mastodon).
      def create_tweet(text:, media_ids: [], poll: nil)
        payload = { text: text }
        payload[:media] = { media_ids: media_ids.map(&:to_s) } if media_ids.present?
        payload[:poll] = poll if poll.present?

        post_json('/2/tweets', payload)
      end

      # GET /2/users/:id/tweets — billed per returned tweet (0.005 $ each);
      # since_id keeps the bill bounded to new tweets only.
      def user_tweets(x_user_id, since_id: nil, max_results: 20)
        params = {
          'exclude' => 'retweets,replies',
          'max_results' => max_results.clamp(5, 100),
          'tweet.fields' => 'created_at,entities,attachments,lang,possibly_sensitive,edit_history_tweet_ids',
          'expansions' => 'attachments.media_keys,attachments.poll_ids',
          'media.fields' => 'url,type,alt_text',
          'poll.fields' => 'options,end_datetime,voting_status',
        }
        params['since_id'] = since_id.to_s if since_id.present?

        get_json("/2/users/#{x_user_id}/tweets", params)
      end

      # GET /2/users/me — identifies the account behind the credentials
      # (billed as a user read, ~0.01 $; used at link time then refreshed
      # weekly). verified_type reveals premium ('blue'/'business' => 25k-char
      # posts, no truncation needed on our side).
      def me
        get_json('/2/users/me', { 'user.fields' => 'verified_type,protected' })
      end

      # Chunked v2 video upload (dedicated endpoints, NOT the legacy
      # command= flow): initialize, 5 MB appends, finalize, then poll the
      # async processing until success. Raises ApiError on processing
      # failure or when max_wait is exhausted. Meant to run on the
      # dedicated epsilon_media queue (sleeps between polls).
      CHUNK_SIZE = 5.megabytes

      def upload_video(io, total_bytes:, category: 'tweet_video', max_wait: 300)
        init     = post_json('/2/media/upload/initialize', media_type: 'video/mp4', total_bytes: total_bytes, media_category: category)
        media_id = init.dig('data', 'id')

        index = 0
        while (chunk = io.read(CHUNK_SIZE))
          append_video_chunk(media_id, chunk, index)
          index += 1
        end

        finalize = post_json("/2/media/upload/#{media_id}/finalize", {})
        wait_for_video_processing!(media_id, finalize.dig('data', 'processing_info'), max_wait: max_wait)

        media_id
      end

      # DELETE /2/tweets/:id — billed ~0.01 $; used to mirror local
      # deletions. X treats deleting a missing tweet as an error, callers
      # treat 404 as already-done.
      def delete_tweet(tweet_id)
        url  = "#{API_BASE}/2/tweets/#{tweet_id}"
        auth = auth_header('DELETE', url)

        parse!(http_client.auth(auth).delete(url))
      end

      # POST /2/media/upload (multipart) — v2 endpoint, the v1.1 one is being
      # retired. Images only in chapter 1.
      def upload_media(io, content_type)
        url  = "#{API_BASE}/2/media/upload"
        auth = auth_header('POST', url)

        response = http_client.auth(auth).post(
          url,
          form: {
            media: HTTP::FormData::File.new(io, content_type: content_type),
            media_category: 'tweet_image',
          }
        )

        data = parse!(response)
        data.dig('data', 'id') || data['media_id_string']
      end

      private

      def append_video_chunk(media_id, chunk, index)
        url  = "#{API_BASE}/2/media/upload/#{media_id}/append"
        auth = auth_header('POST', url)

        response = http_client.auth(auth).post(
          url,
          form: {
            media: HTTP::FormData::File.new(StringIO.new(chunk), content_type: 'application/octet-stream', filename: 'chunk'),
            segment_index: index,
          }
        )

        raise ApiError.new(response.code, response.body.to_s) unless (200..299).cover?(response.code)
      end

      def wait_for_video_processing!(media_id, processing_info, max_wait:)
        deadline = Time.current + max_wait

        while processing_info.present?
          case processing_info['state']
          when 'succeeded'
            return
          when 'failed'
            raise ApiError.new(422, "video processing failed: #{processing_info.dig('error', 'message')}")
          end

          raise ApiError.new(408, 'video processing timed out') if Time.current >= deadline

          sleep((processing_info['check_after_secs'] || 2).clamp(1, 15))
          status = get_json('/2/media/upload', { 'command' => 'STATUS', 'media_id' => media_id })
          processing_info = status.dig('data', 'processing_info')
        end
      end

      def post_json(path, payload)
        url  = "#{API_BASE}#{path}"
        auth = auth_header('POST', url)

        parse!(http_client.auth(auth).post(url, json: payload))
      end

      def get_json(path, params)
        url  = "#{API_BASE}#{path}"
        auth = auth_header('GET', url, params)

        parse!(http_client.auth(auth).get(url, params: params))
      end

      def auth_header(method, url, query_params = {})
        @bearer ? "Bearer #{@bearer}" : @signature.header(method, url, query_params)
      end

      def parse!(response)
        body = response.body.to_s

        raise ApiError.new(response.code, body) unless (200..299).cover?(response.code)

        body.present? ? JSON.parse(body) : {}
      end

      def http_client
        HTTP.timeout(connect: OPEN_TIMEOUT, read: READ_TIMEOUT)
      end
    end
  end
end
