# frozen_string_literal: true

module Epsilon
  module X
    # Fans the 15-minute receive poll out to one ReceiveWorker per active
    # connection, with a small jitter so connections never hit the X API as a
    # burst.
    class ReceivePollScheduler
      include Sidekiq::Worker

      sidekiq_options queue: 'scheduler', retry: 0

      JITTER = 60

      def perform
        return unless Epsilon::X.enabled?

        Epsilon::XConnection.receivable.pluck(:id).each do |connection_id|
          ReceiveWorker.perform_in(rand(JITTER).seconds, connection_id)
        end
      end
    end
  end
end
