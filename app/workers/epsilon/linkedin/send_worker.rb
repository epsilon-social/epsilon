# frozen_string_literal: true

module Epsilon
  module Linkedin
    # Crossposts one local status to the linked LinkedIn account. Same
    # eligibility rules as the X bridge; text-only in v1 (images follow).
    class SendWorker
      include Sidekiq::Worker

      sidekiq_options queue: 'epsilon_x', retry: 3

      def perform(status_id)
        return unless Epsilon::Linkedin.enabled?

        status = Status.find_by(id: status_id)
        return if status.nil? || !eligible?(status)

        @connection = ::Epsilon::LinkedinConnection.sendable_for(status.account_id).first
        return if @connection.nil?
        return if already_bridged?(status)
        return if expired_or_capped?

        deliver!(status)
      end

      private

      def eligible?(status)
        status.local? &&
          status.public_visibility? &&
          !status.reblog? &&
          !status.reply? &&
          status.quote.nil? &&
          !status.sensitive? &&
          status.spoiler_text.blank?
      end

      def already_bridged?(status)
        ::Epsilon::LinkedinPostLink.exists?(status_id: status.id)
      end

      def expired_or_capped?
        if @connection.token_expired?
          # Self-serve tokens (~60 days) have no refresh: the user must re-link.
          @connection.mark_error!('LinkedIn token expired — re-link needed')
          Rails.logger.warn("[EPSILON LINKEDIN] Connection ##{@connection.id} token expired, disabled")
          return true
        end

        if budget.sent_today(@connection) >= @connection.send_daily_cap
          Rails.logger.warn("[EPSILON LINKEDIN] Send cap reached for connection ##{@connection.id}")
          return true
        end

        false
      end

      def deliver!(status)
        text = Formatter.post_text(status)
        return if text.blank?

        post_urn = @connection.client.create_post(author_urn: @connection.member_urn, text: text)

        ::Epsilon::LinkedinPostLink.create!(connection: @connection, direction: :sent, status_id: status.id, linkedin_post_urn: post_urn.to_s)
        budget.track_sent!(@connection)

        Rails.logger.info("[EPSILON LINKEDIN] Sent status ##{status.id} as #{post_urn}")
      rescue Client::ApiError => e
        handle_api_error(e, status)
      rescue ActiveRecord::RecordNotUnique
        # Concurrent/retried job already recorded the link.
      end

      def handle_api_error(error, status)
        if error.unauthorized?
          @connection.mark_error!(error.message)
          Rails.logger.error("[EPSILON LINKEDIN] Connection ##{@connection.id} unauthorized, disabled")
        elsif error.http_status == 422 && error.body.to_s.include?('duplicate')
          Rails.logger.warn("[EPSILON LINKEDIN] Duplicate post for status ##{status.id}, skipping")
        else
          raise error
        end
      end

      def budget
        @budget ||= Budget.new
      end
    end
  end
end
