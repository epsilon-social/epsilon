# frozen_string_literal: true

module Epsilon
  module Bridge
    # Unified product quotas (decision 01/12/2026): "N posts relayed per
    # day" and "N posts imported per day" PER ACCOUNT, counted once per
    # post whatever the number of destination bridges. Redis SETs keyed by
    # day give exactly-once semantics across bridges and job retries: X and
    # LinkedIn both SADD the same post id, the quota moves by one.
    #
    # Caps live on the BridgeAccessGrant (the bridge-wide object); the
    # per-bridge ledgers keep tracking per-platform volumes/costs for the
    # dashboard — they just no longer drive quotas.
    class Quota
      include Redisable

      KEY_TTL = 2.days.seconds.to_i

      def sent_today(account_id)
        redis.scard(key(:sent, account_id))
      end

      def received_today(account_id)
        redis.scard(key(:received, account_id))
      end

      # member: the post about to be processed. A post ALREADY counted (by
      # another bridge or a retried job) never blocks: it is the same quota
      # unit, and refusing it would leave a half-mirrored post.
      def over_send_cap?(account_id, member: nil)
        return false if member && redis.sismember(key(:sent, account_id), member.to_s)

        sent_today(account_id) >= send_cap(account_id)
      end

      def over_receive_cap?(account_id, member: nil)
        return false if member && redis.sismember(key(:received, account_id), member.to_s)

        received_today(account_id) >= receive_cap(account_id)
      end

      def track_sent!(account_id, status_id)
        track!(:sent, account_id, status_id)
      end

      def track_received!(account_id, external_id)
        track!(:received, account_id, external_id)
      end

      # No grant (revoked mid-flight) => cap 0 => everything stops.
      def send_cap(account_id)
        grant(account_id)&.send_daily_cap || 0
      end

      def receive_cap(account_id)
        grant(account_id)&.receive_daily_cap || 0
      end

      private

      def track!(direction, account_id, member)
        new_member = redis.sadd?(key(direction, account_id), member.to_s)
        redis.expire(key(direction, account_id), KEY_TTL)

        # Burst detection counts QUOTA units (a post fanned out to two
        # bridges is one event, retries are zero) — rate, not API calls.
        Burst.new.track!(direction, account_id) if new_member
      end

      def grant(account_id)
        ::Epsilon::BridgeAccessGrant.find_by(account_id: account_id)
      end

      def key(direction, account_id)
        "epsilon:bridge:#{direction}:#{account_id}:#{Time.zone.today.iso8601}"
      end
    end
  end
end
