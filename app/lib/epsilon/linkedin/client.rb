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
      # content: optional content union ({ poll: … }, { media: … } or
      # { multiImage: … }); visibility: PUBLIC or CONNECTIONS (1st degree).
      def create_post(author_urn:, text:, visibility: 'PUBLIC', content: nil)
        payload = {
          author: author_urn,
          commentary: text,
          visibility: visibility,
          distribution: { feedDistribution: 'MAIN_FEED', targetEntities: [], thirdPartyDistributionChannels: [] },
          lifecycleState: 'PUBLISHED',
          isReshareDisabledByAuthor: false,
        }
        payload[:content] = content if content.present?

        response = http.auth("Bearer #{@access_token}").headers(rest_headers).post("#{API_BASE}/rest/posts", json: payload)

        raise ApiError.new(response.code, response.body.to_s) unless (200..299).cover?(response.code)

        response.headers['x-restli-id'].presence || response.headers['X-RestLi-Id'].presence
      end

      # Images API, two-step: initializeUpload declares the asset and returns
      # a pre-signed URL + the image URN; the binary is then PUT there. The
      # URN is usable in post content once processing completes (LinkedIn
      # accepts referencing it immediately).
      def upload_image(io, owner_urn:)
        init = http.auth("Bearer #{@access_token}").headers(rest_headers)
          .post("#{API_BASE}/rest/images?action=initializeUpload", json: { initializeUploadRequest: { owner: owner_urn } })
        data = parse!(init)

        upload_url = data.dig('value', 'uploadUrl')
        image_urn  = data.dig('value', 'image')
        raise ApiError.new(init.code, 'initializeUpload returned no upload URL') if upload_url.blank? || image_urn.blank?

        upload = HTTP.timeout(connect: OPEN_TIMEOUT, read: 120)
          .auth("Bearer #{@access_token}")
          .put(upload_url, body: io.read)
        raise ApiError.new(upload.code, upload.body.to_s) unless (200..299).cover?(upload.code)

        image_urn
      end

      # Videos API multipart upload: initialize (fileSizeBytes) → PUT each
      # 4 MB part collecting the ETags → finalizeUpload → poll until the
      # async processing reaches AVAILABLE. Returns the video URN. Meant to
      # run on the dedicated epsilon_media queue (sleeps between polls).
      def upload_video(io, owner_urn:, file_size:, max_wait: 300)
        init  = parse!(http.auth("Bearer #{@access_token}").headers(rest_headers)
                  .post("#{API_BASE}/rest/videos?action=initializeUpload",
                        json: { initializeUploadRequest: { owner: owner_urn, fileSizeBytes: file_size, uploadCaptions: false, uploadThumbnail: false } }))
        value = init.fetch('value')

        etags = value.fetch('uploadInstructions').map do |part|
          upload_video_part(io, part)
        end

        finalize = http.auth("Bearer #{@access_token}").headers(rest_headers)
          .post("#{API_BASE}/rest/videos?action=finalizeUpload",
                json: { finalizeUploadRequest: { video: value.fetch('video'), uploadToken: value['uploadToken'].to_s, uploadedPartIds: etags } })
        raise ApiError.new(finalize.code, finalize.body.to_s) unless (200..299).cover?(finalize.code)

        wait_for_video!(value.fetch('video'), max_wait: max_wait)
        value.fetch('video')
      end

      # Edits are unrestricted on LinkedIn (no Premium gate, no time window):
      # PARTIAL_UPDATE on commentary only — post content is immutable.
      def update_post_commentary(post_urn, text)
        response = http.auth("Bearer #{@access_token}")
          .headers(rest_headers.merge('X-RestLi-Method' => 'PARTIAL_UPDATE'))
          .post("#{API_BASE}/rest/posts/#{CGI.escape(post_urn)}", json: { patch: { :$set => { commentary: text } } })

        raise ApiError.new(response.code, response.body.to_s) unless (200..299).cover?(response.code)

        true
      end

      # Idempotent on LinkedIn's side: deleting an already-deleted post
      # still returns 204.
      def delete_post(post_urn)
        response = http.auth("Bearer #{@access_token}")
          .headers(rest_headers.merge('X-RestLi-Method' => 'DELETE'))
          .delete("#{API_BASE}/rest/posts/#{CGI.escape(post_urn)}")

        raise ApiError.new(response.code, response.body.to_s) unless (200..299).cover?(response.code)

        true
      end

      private

      def upload_video_part(io, part)
        bytes    = io.read(part.fetch('lastByte') - part.fetch('firstByte') + 1)
        response = HTTP.timeout(connect: OPEN_TIMEOUT, read: 120)
          .auth("Bearer #{@access_token}")
          .headers('Content-Type' => 'application/octet-stream')
          .put(part.fetch('uploadUrl'), body: bytes)

        raise ApiError.new(response.code, response.body.to_s) unless (200..299).cover?(response.code)

        response.headers['etag'].presence || response.headers['ETag'].presence
      end

      def wait_for_video!(video_urn, max_wait:)
        deadline = Time.current + max_wait

        loop do
          video = parse!(http.auth("Bearer #{@access_token}").headers(rest_headers).get("#{API_BASE}/rest/videos/#{CGI.escape(video_urn)}"))

          case video['status']
          when 'AVAILABLE'
            return
          when 'PROCESSING_FAILED'
            raise ApiError.new(422, "video processing failed: #{video['processingFailureReason']}")
          end

          raise ApiError.new(408, 'video processing timed out') if Time.current >= deadline

          sleep 2
        end
      end

      def rest_headers
        { 'LinkedIn-Version' => API_VERSION, 'X-Restli-Protocol-Version' => '2.0.0' }
      end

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
