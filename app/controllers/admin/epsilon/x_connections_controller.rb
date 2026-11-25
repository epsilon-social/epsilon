# frozen_string_literal: true

module Admin
  module Epsilon
    # X bridge admin: tester access grants and linked connections.
    # :id is the ACCOUNT id everywhere (the page is account-centric: a grant
    # may exist with or without a linked connection).
    class XConnectionsController < Admin::BaseController
      PER_PAGE = 40

      def index
        authorize :epsilon_x_connection, :index?

        @grants = ::Epsilon::XAccessGrant.includes(:account, :granted_by_account).joins(:account).order(created_at: :desc)
        # Qualified column: the query may reference accounts twice (grantee +
        # granted_by), which makes Account.matches_username ambiguous.
        @grants = @grants.where('LOWER(accounts.username) LIKE LOWER(?)', "#{params[:q].to_s.strip.delete_prefix('@')}%") if params[:q].present?
        @grants = @grants.page(params[:page]).per(PER_PAGE)

        @connections = ::Epsilon::XConnection.where(account_id: @grants.map(&:account_id)).index_by(&:account_id)
      end

      def show
        authorize :epsilon_x_connection, :show?
        set_account_and_grant

        @connection = ::Epsilon::XConnection.find_by(account: @account)
        return if @connection.nil?

        budget          = ::Epsilon::X::Budget.new
        @sent_today     = budget.sent_today(@connection)
        @received_today = budget.received_today(@connection)
      end

      def create
        authorize :epsilon_x_connection, :create?

        username = params[:username].to_s.strip.delete_prefix('@')
        account  = Account.find_local(username)

        if account.nil?
          redirect_to admin_epsilon_x_connections_path, flash: { error: t('admin.epsilon.x_connections.no_such_account', username: username) }
        else
          ::Epsilon::XAccessGrant.find_or_create_by!(account: account) { |grant| grant.granted_by_account = current_account }
          Rails.logger.info("[EPSILON X] Admin @#{current_account.username} granted bridge access to @#{account.username}")

          redirect_to admin_epsilon_x_connections_path, notice: t('admin.epsilon.x_connections.granted', username: account.username)
        end
      end

      def update
        authorize :epsilon_x_connection, :update?
        set_account_and_grant

        connection = ::Epsilon::XConnection.find_by!(account: @account)
        connection.update!(connection_params)

        redirect_to admin_epsilon_x_connection_path(@account.id), notice: t('admin.epsilon.x_connections.updated')
      end

      # Cuts the connection (revocation + destroy) but keeps the access grant:
      # the tester can re-link without an admin round-trip.
      def unlink
        authorize :epsilon_x_connection, :destroy?
        set_account_and_grant

        connection = ::Epsilon::XConnection.find_by!(account: @account)
        ::Epsilon::X::OAuthFlow.revoke(connection.access_token) if connection.oauth2?
        connection.destroy!

        Rails.logger.info("[EPSILON X] Admin @#{current_account.username} unlinked X account of @#{@account.username}")

        redirect_to admin_epsilon_x_connection_path(@account.id), notice: t('admin.epsilon.x_connections.unlinked')
      end

      # Full revocation: connection (if any) AND access grant.
      def destroy
        authorize :epsilon_x_connection, :destroy?
        set_account_and_grant

        connection = ::Epsilon::XConnection.find_by(account: @account)

        if connection
          ::Epsilon::X::OAuthFlow.revoke(connection.access_token) if connection.oauth2?
          connection.destroy!
        end

        @grant.destroy!
        Rails.logger.info("[EPSILON X] Admin @#{current_account.username} revoked bridge access of @#{@account.username}")

        redirect_to admin_epsilon_x_connections_path, notice: t('admin.epsilon.x_connections.access_revoked', username: @account.username)
      end

      private

      def set_account_and_grant
        @account = Account.find(params[:id])
        @grant   = ::Epsilon::XAccessGrant.find_by!(account: @account)
      end

      def connection_params
        params.require(:epsilon_x_connection).permit(:send_enabled, :receive_enabled, :send_daily_cap, :receive_daily_cap)
      end
    end
  end
end
