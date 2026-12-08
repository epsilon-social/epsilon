# frozen_string_literal: true

module Epsilon
  module Youtube
    # WebSub (PubSubHubbub) subscription to a channel's video feed. Free,
    # push-based, no API quota. The hub validates our callback (GET
    # challenge) and then POSTs an Atom entry on every new/edited video,
    # signed with the secret we provide here.
    module Subscriber
      HUB       = 'https://pubsubhubbub.appspot.com/subscribe'
      TOPIC_FMT = 'https://www.youtube.com/xml/feeds/videos.xml?channel_id=%s'
      LEASE     = 10.days.to_i

      module_function

      def subscribe!(connection)
        request('subscribe', connection)
        connection.update!(lease_expires_at: LEASE.seconds.from_now)
        true
      rescue HTTP::Error => e
        Rails.logger.warn("[EPSILON YOUTUBE] Subscribe failed for channel #{connection.channel_id}: #{e.message}")
        false
      end

      def unsubscribe!(connection)
        request('unsubscribe', connection)
        true
      rescue HTTP::Error => e
        Rails.logger.warn("[EPSILON YOUTUBE] Unsubscribe failed for channel #{connection.channel_id}: #{e.message}")
        false
      end

      # Shared secret used to sign (and verify) hub notifications. Derived
      # from secret_key_base so it is stable without a new env var; an env
      # override is honored for rotation.
      def secret
        ENV.fetch('EPSILON_YOUTUBE_WEBSUB_SECRET') do
          Digest::SHA256.hexdigest("youtube-websub:#{Rails.application.secret_key_base}")
        end
      end

      def topic_for(channel_id)
        format(TOPIC_FMT, channel_id)
      end

      def callback_url
        "https://#{Rails.configuration.x.web_domain}/api/epsilon/youtube/webhook"
      end

      def request(mode, connection)
        response = HTTP.timeout(connect: 10, read: 30).post(HUB, form: {
          'hub.mode' => mode,
          'hub.topic' => topic_for(connection.channel_id),
          'hub.callback' => callback_url,
          'hub.verify' => 'async',
          'hub.secret' => secret,
          'hub.lease_seconds' => LEASE,
        })

        Rails.logger.info("[EPSILON YOUTUBE] #{mode} channel #{connection.channel_id}: HTTP #{response.code}")
        response
      end
    end
  end
end
