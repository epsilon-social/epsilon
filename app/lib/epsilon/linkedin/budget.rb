# frozen_string_literal: true

module Epsilon
  module Linkedin
    # The LinkedIn API is free: these counters are anti-abuse (and future
    # dashboard food), not billing protection. Same Redis pattern as the X
    # budget, separate keyspace.
    class Budget
      include Redisable

      KEY_TTL = 2.days.seconds.to_i

      def sent_today(connection)
        redis.get(key(connection)).to_i
      end

      def track_sent!(connection)
        redis.multi do |transaction|
          transaction.incr(key(connection))
          transaction.expire(key(connection), KEY_TTL)
        end

        # Persistent ledger: free API but monitored volumes (dashboard).
        ::Epsilon::LinkedinOperationRollup.track!(connection.id, :sent)
      end

      private

      def key(connection)
        "epsilon:linkedin:sent:#{connection.id}:#{Time.zone.today.iso8601}"
      end
    end
  end
end
