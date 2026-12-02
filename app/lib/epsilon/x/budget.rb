# frozen_string_literal: true

module Epsilon
  module X
    # Cost guardrails. Every X API write/read is billed (pay-per-use), so a
    # state bug that loops is a real invoice: per-connection daily caps bound
    # each user, the global daily cap is the app-wide circuit breaker.
    class Budget
      include Redisable

      KEY_TTL = 2.days.seconds.to_i

      # Admin-tunable circuit breaker (epsilon_x_settings), env as fallback.
      def global_cap
        ::Epsilon::XSetting.global_daily_ops_cap
      end

      def over_global_cap?
        current(global_key) >= global_cap
      end

      def near_global_cap?
        current(global_key) >= (global_cap * 0.8).floor
      end

      def sent_today(connection)
        current(connection_key(connection, :sent))
      end

      def received_today(connection)
        current(connection_key(connection, :received))
      end

      # Billed operations are tracked globally (circuit breaker), per
      # connection (user caps) — both in Redis, ephemeral — and in the
      # persistent daily rollups that feed the cost dashboard.
      def track!(connection, direction, operations: 1, with_link: false)
        redis.multi do |transaction|
          [global_key, connection_key(connection, direction)].each do |key|
            transaction.incrby(key, operations)
            transaction.expire(key, KEY_TTL)
          end
        end

        ::Epsilon::XOperationRollup.track!(connection.id, rollup_field(direction, with_link), operations)
        maybe_alert_global_cap!
      end

      # Mirrored deletions ($0.01): counted against the global circuit
      # breaker and in the ledger — not against per-user send/receive caps
      # (deleting must never be blocked by a quota).
      def track_delete!(connection)
        redis.multi do |transaction|
          transaction.incrby(global_key, 1)
          transaction.expire(global_key, KEY_TTL)
        end

        ::Epsilon::XOperationRollup.track!(connection.id, :deletes)
      end

      private

      # One email per day, when the 80% threshold is first crossed: the
      # admins must raise the breaker (dashboard) or investigate BEFORE the
      # hard stop silences the whole bridge.
      def maybe_alert_global_cap!
        return unless near_global_cap?
        return unless redis.set("epsilon:x:cap_alert:#{Time.zone.today.iso8601}", '1', nx: true, ex: KEY_TTL)

        current = current(global_key)
        User.those_who_can(:manage_users).includes(:account).find_each do |admin|
          ::Epsilon::BridgeMailer.with(recipient: admin.account).global_cap_alert(current, global_cap).deliver_later
        end
      end

      def rollup_field(direction, with_link)
        return :received unless direction == :sent

        with_link ? :sent_with_link : :sent_plain
      end

      def current(key)
        redis.get(key).to_i
      end

      def global_key
        "epsilon:x:ops:#{Time.zone.today.iso8601}"
      end

      def connection_key(connection, direction)
        "epsilon:x:#{direction}:#{connection.id}:#{Time.zone.today.iso8601}"
      end
    end
  end
end
