# frozen_string_literal: true

module Epsilon
  module X
    # Cost guardrails. Every X API write/read is billed (pay-per-use), so a
    # state bug that loops is a real invoice: per-connection daily caps bound
    # each user, the global daily cap is the app-wide circuit breaker.
    class Budget
      include Redisable

      GLOBAL_DAILY_OPS_CAP = ENV.fetch('EPSILON_X_DAILY_OPS_CAP', 100).to_i
      KEY_TTL = 2.days.seconds.to_i

      def over_global_cap?
        current(global_key) >= GLOBAL_DAILY_OPS_CAP
      end

      def near_global_cap?
        current(global_key) >= (GLOBAL_DAILY_OPS_CAP * 0.8).floor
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
      end

      private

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
