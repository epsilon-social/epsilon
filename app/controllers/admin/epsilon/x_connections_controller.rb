# frozen_string_literal: true

module Admin
  module Epsilon
    # X bridge admin: tester access grants and linked connections.
    # :id is the ACCOUNT id everywhere (the page is account-centric: a grant
    # may exist with or without a linked connection).
    class XConnectionsController < Admin::BaseController
      PER_PAGE = 40

      # Monthly X pay-per-use read allowance (above it: Enterprise).
      MONTHLY_READ_CAP = 3_000_000

      # Anti-bot signal: while grants are hand-delivered (beta) the admin IS
      # the filter, so a young account only triggers a WARNING. Flip back to
      # a hard block when grants become self-serve (chapter 3).
      MIN_ACCOUNT_AGE = 7.days

      SUMS_SQL = ::Epsilon::XOperationRollup::TARIFFS_USD.keys.map { |field| "COALESCE(SUM(#{field}), 0) AS #{field}" }.join(', ').freeze

      LINKEDIN_SUMS_SQL = ::Epsilon::LinkedinOperationRollup::FIELDS.map { |field| "COALESCE(SUM(#{field}), 0) AS #{field}" }.join(', ').freeze

      YOUTUBE_SUMS_SQL = ::Epsilon::YoutubeOperationRollup::FIELDS.map { |field| "COALESCE(SUM(#{field}), 0) AS #{field}" }.join(', ').freeze

      def index
        authorize :epsilon_x_connection, :index?

        @grants = ::Epsilon::BridgeAccessGrant.includes(:account, :granted_by_account).joins(:account).order(created_at: :desc)
        # Qualified column: the query may reference accounts twice (grantee +
        # granted_by), which makes Account.matches_username ambiguous.
        @grants = @grants.where('LOWER(accounts.username) LIKE LOWER(?)', "#{params[:q].to_s.strip.delete_prefix('@')}%") if params[:q].present?
        @grants = @grants.page(params[:page]).per(PER_PAGE)

        @connections = ::Epsilon::XConnection.where(account_id: @grants.map(&:account_id)).index_by(&:account_id)
      end

      # Cost dashboard: the HTML page carries the overview boxes, the JSON
      # variant feeds the interactive chart (period / metric / tester).
      def costs
        authorize :epsilon_x_connection, :index?

        respond_to do |format|
          format.html { load_cost_overview }
          format.json { render json: cost_series_payload }
        end
      end

      # Admin-tunable circuit breaker: the global cap must grow with the
      # user base without a redeploy.
      def update_cap
        authorize :epsilon_x_connection, :update?

        cap = ::Epsilon::XSetting.update_global_daily_ops_cap!(params[:global_daily_ops_cap])
        Rails.logger.info("[EPSILON X] Admin @#{current_account.username} set the global daily ops cap to #{cap}")

        redirect_to costs_admin_epsilon_x_connections_path, notice: t('admin.epsilon.x_connections.costs.cap_updated', cap: cap)
      rescue ArgumentError
        redirect_to costs_admin_epsilon_x_connections_path, flash: { error: t('admin.epsilon.x_connections.costs.cap_invalid') }
      end

      def show
        authorize :epsilon_x_connection, :show?
        set_account_and_grant

        @connection          = ::Epsilon::XConnection.find_by(account: @account)
        @linkedin_connection = ::Epsilon::LinkedinConnection.find_by(account: @account)

        quota           = ::Epsilon::Bridge::Quota.new
        @sent_today     = quota.sent_today(@account.id)
        @received_today = quota.received_today(@account.id)
        @frozen         = ::Epsilon::Bridge::Burst.new.frozen?(@account.id)
      end

      def create
        authorize :epsilon_x_connection, :create?

        username = params[:username].to_s.strip.delete_prefix('@')
        account  = Account.find_local(username)

        if account.nil?
          redirect_to admin_epsilon_x_connections_path, flash: { error: t('admin.epsilon.x_connections.no_such_account', username: username) }
        else
          ::Epsilon::BridgeAccessGrant.find_or_create_by!(account: account) { |grant| grant.granted_by_account = current_account }
          Rails.logger.info("[EPSILON X] Admin @#{current_account.username} granted bridge access to @#{account.username}")

          if account.created_at > MIN_ACCOUNT_AGE.ago
            redirect_to admin_epsilon_x_connections_path, flash: { warning: t('admin.epsilon.x_connections.too_young', username: account.username, days: MIN_ACCOUNT_AGE.in_days.to_i) }
          else
            redirect_to admin_epsilon_x_connections_path, notice: t('admin.epsilon.x_connections.granted', username: account.username)
          end
        end
      end

      # Two forms post here: the per-connection toggles and the grant-level
      # unified quota (editable even before any account is linked).
      def update
        authorize :epsilon_x_connection, :update?
        set_account_and_grant

        @grant.update!(grant_params) if params[:epsilon_bridge_access_grant].present?

        if params[:epsilon_x_connection].present?
          connection = ::Epsilon::XConnection.find_by!(account: @account)
          connection.update!(connection_params)
          ::Epsilon::X::SubscriptionManager.sync!(connection)
        end

        redirect_to admin_epsilon_x_connection_path(@account.id), notice: t('admin.epsilon.x_connections.updated')
      end

      # Cuts the connection (revocation + destroy) but keeps the access grant:
      # the tester can re-link without an admin round-trip.
      def unlink
        authorize :epsilon_x_connection, :destroy?
        set_account_and_grant

        connection = ::Epsilon::XConnection.find_by!(account: @account)
        ::Epsilon::X::SubscriptionManager.unsubscribe!(connection)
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
          ::Epsilon::X::SubscriptionManager.unsubscribe!(connection)
          ::Epsilon::X::OAuthFlow.revoke(connection.access_token) if connection.oauth2?
          connection.destroy!
        end

        @grant.destroy!
        Rails.logger.info("[EPSILON X] Admin @#{current_account.username} revoked bridge access of @#{@account.username}")

        redirect_to admin_epsilon_x_connections_path, notice: t('admin.epsilon.x_connections.access_revoked', username: @account.username)
      end

      private

      def load_cost_overview
        today  = Time.zone.today
        month  = ::Epsilon::XOperationRollup.for_month(today)
        totals = month.select(Arel.sql(SUMS_SQL)).take

        @month_cost       = row_cost(totals)
        @month_projection = today.day.positive? ? (@month_cost / today.day) * today.end_of_month.day : 0
        @month_reads      = totals[:received].to_i
        @read_cap         = MONTHLY_READ_CAP

        sent_total        = totals[:sent_plain].to_i + totals[:sent_with_link].to_i
        @link_share       = sent_total.positive? ? (totals[:sent_with_link].to_f / sent_total * 100).round : nil

        today_row  = ::Epsilon::XOperationRollup.where(day: today).select(Arel.sql(SUMS_SQL)).take
        @today_ops = ::Epsilon::XOperationRollup::TARIFFS_USD.keys.sum { |field| today_row[field].to_i }
        @global_cap = ::Epsilon::XSetting.global_daily_ops_cap

        @testers_invited = ::Epsilon::BridgeAccessGrant.count
        @testers_linked  = ::Epsilon::XConnection.count
        @testers_active  = month.distinct.count(:epsilon_x_connection_id)

        # LinkedIn: free API but monitored volumes (bursts, anomalies).
        linkedin_month      = ::Epsilon::LinkedinOperationRollup.for_month(today)
        linkedin_totals     = linkedin_month.select(Arel.sql(LINKEDIN_SUMS_SQL)).take
        @linkedin_month_ops = ::Epsilon::LinkedinOperationRollup::FIELDS.sum { |field| linkedin_totals[field].to_i }
        @linkedin_linked    = ::Epsilon::LinkedinConnection.count

        youtube_month      = ::Epsilon::YoutubeOperationRollup.for_month(today)
        youtube_totals     = youtube_month.select(Arel.sql(YOUTUBE_SUMS_SQL)).take
        @youtube_month_ops = ::Epsilon::YoutubeOperationRollup::FIELDS.sum { |field| youtube_totals[field].to_i }
        @youtube_linked    = ::Epsilon::YoutubeConnection.count

        @top_spender = top_spender(month)
      end

      def top_spender(month_scope)
        rows = month_scope.group(:epsilon_x_connection_id).select(Arel.sql("epsilon_x_connection_id, #{SUMS_SQL}"))
        best = rows.max_by { |row| row_cost(row) }
        return nil if best.nil?

        connection = ::Epsilon::XConnection.find_by(id: best[:epsilon_x_connection_id])
        return nil if connection.nil?

        { username: connection.account.username, cost: row_cost(best) }
      end

      def cost_series_payload
        period         = params[:period].presence_in(%w(7d 30d 12m all)) || '30d'
        scope          = series_scope
        linkedin_scope = linkedin_series_scope
        youtube_scope  = youtube_series_scope

        from, granularity =
          case period
          when '7d'  then [6.days.ago.to_date, :day]
          when '30d' then [29.days.ago.to_date, :day]
          when '12m' then [11.months.ago.beginning_of_month.to_date, :month]
          else [[scope.minimum(:day), linkedin_scope.minimum(:day)].compact.min&.beginning_of_month, :month]
          end

        if from
          scope          = scope.where(day: from..)
          linkedin_scope = linkedin_scope.where(day: from..)
          youtube_scope  = youtube_scope.where(day: from..)
        end

        { granularity: granularity, points: series_points(scope, linkedin_scope, youtube_scope, from, granularity) }
      end

      def series_scope
        scope = ::Epsilon::XOperationRollup.all
        return scope if params[:username].blank?

        account    = filtered_account
        connection = account && ::Epsilon::XConnection.find_by(account: account)

        connection ? scope.where(epsilon_x_connection_id: connection.id) : scope.none
      end

      def linkedin_series_scope
        scope = ::Epsilon::LinkedinOperationRollup.all
        return scope if params[:username].blank?

        account    = filtered_account
        connection = account && ::Epsilon::LinkedinConnection.find_by(account: account)

        connection ? scope.where(epsilon_linkedin_connection_id: connection.id) : scope.none
      end

      def youtube_series_scope
        scope = ::Epsilon::YoutubeOperationRollup.all
        return scope if params[:username].blank?

        account    = filtered_account
        connection = account && ::Epsilon::YoutubeConnection.find_by(account: account)

        connection ? scope.where(epsilon_youtube_connection_id: connection.id) : scope.none
      end

      def filtered_account
        @filtered_account ||= Account.find_local(params[:username].to_s.strip.delete_prefix('@'))
      end

      def series_points(scope, linkedin_scope, youtube_scope, from, granularity)
        bucket_sql = granularity == :day ? 'day' : "DATE_TRUNC('month', day)::date"
        rows = scope.group(Arel.sql(bucket_sql)).select(Arel.sql("#{bucket_sql} AS bucket, #{SUMS_SQL}")).index_by { |row| row[:bucket].to_date }
        linkedin_rows = linkedin_scope.group(Arel.sql(bucket_sql))
          .select(Arel.sql("#{bucket_sql} AS bucket, #{LINKEDIN_SUMS_SQL}"))
          .index_by { |row| row[:bucket].to_date }
        youtube_rows = youtube_scope.group(Arel.sql(bucket_sql))
          .select(Arel.sql("#{bucket_sql} AS bucket, #{YOUTUBE_SUMS_SQL}"))
          .index_by { |row| row[:bucket].to_date }

        each_bucket(from, granularity).map do |bucket|
          row          = rows[bucket]
          linkedin_row = linkedin_rows[bucket]

          point = { date: bucket.iso8601 }
          ::Epsilon::XOperationRollup::TARIFFS_USD.each_key { |field| point[field] = row ? row[field].to_i : 0 }
          point[:operations] = point.slice(*::Epsilon::XOperationRollup::TARIFFS_USD.keys).values.sum
          point[:cost] = row ? row_cost(row).round(4) : 0
          # LinkedIn series: operations only — the API is free, its cost
          # line is a flat zero by construction.
          point[:linkedin_operations] = linkedin_row ? ::Epsilon::LinkedinOperationRollup::FIELDS.sum { |field| linkedin_row[field].to_i } : 0
          youtube_row = youtube_rows[bucket]
          point[:youtube_operations] = youtube_row ? ::Epsilon::YoutubeOperationRollup::FIELDS.sum { |field| youtube_row[field].to_i } : 0
          point
        end
      end

      def each_bucket(from, granularity)
        today = Time.zone.today
        start = from || today

        if granularity == :day
          (start..today).to_a
        else
          buckets = []
          cursor = start.beginning_of_month
          while cursor <= today
            buckets << cursor
            cursor = cursor.next_month
          end
          buckets
        end
      end

      def row_cost(row)
        ::Epsilon::XOperationRollup::TARIFFS_USD.sum { |field, tariff| row[field].to_i * tariff }
      end

      def set_account_and_grant
        @account = Account.find(params[:id])
        @grant   = ::Epsilon::BridgeAccessGrant.find_by!(account: @account)
      end

      def connection_params
        params.require(:epsilon_x_connection).permit(:send_enabled, :receive_enabled)
      end

      def grant_params
        params.require(:epsilon_bridge_access_grant).permit(:send_daily_cap, :receive_daily_cap)
      end
    end
  end
end
