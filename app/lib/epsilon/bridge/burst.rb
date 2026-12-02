# frozen_string_literal: true

module Epsilon
  module Bridge
    # Anti-bot speed bump. The daily quota bounds the TOTAL; this bounds the
    # RATE: no human relays 6 posts in 10 minutes, scripts always do. A trip
    # freezes the account's bridges for an hour (Redis TTL — self-healing,
    # no DB state to clean up) and emails the user + the admins.
    class Burst
      include Redisable

      WINDOW        = 10.minutes.seconds.to_i
      SEND_LIMIT    = 6
      RECEIVE_LIMIT = 20
      FREEZE_TTL    = 1.hour.seconds.to_i

      LIMITS = { sent: SEND_LIMIT, received: RECEIVE_LIMIT }.freeze

      def frozen?(account_id)
        redis.exists?(freeze_key(account_id))
      end

      # Called by Quota tracking: counts the event in the 10-minute window
      # and trips the freeze when the rate limit is crossed.
      def track!(direction, account_id)
        count = redis.incr(window_key(direction, account_id))
        redis.expire(window_key(direction, account_id), WINDOW)

        trip!(direction, account_id) if count > LIMITS.fetch(direction)
      end

      def unfreeze!(account_id)
        redis.del(freeze_key(account_id))
      end

      private

      def trip!(direction, account_id)
        # NX: a sustained burst trips (and emails) only once per freeze.
        return unless redis.set(freeze_key(account_id), direction, nx: true, ex: FREEZE_TTL)

        account = Account.find_by(id: account_id)
        return if account.nil?

        Rails.logger.warn("[EPSILON BRIDGE] Burst #{direction} — bridges of @#{account.username} frozen for 1 hour")

        ::Epsilon::BridgeMailer.with(recipient: account).connection_frozen(direction.to_s).deliver_later if account.user_email.present?
        User.those_who_can(:manage_users).includes(:account).find_each do |admin|
          ::Epsilon::BridgeMailer.with(recipient: admin.account).connection_frozen_admin(account, direction.to_s).deliver_later
        end
      end

      def window_key(direction, account_id)
        "epsilon:bridge:burst:#{direction}:#{account_id}"
      end

      def freeze_key(account_id)
        "epsilon:bridge:frozen:#{account_id}"
      end
    end
  end
end
