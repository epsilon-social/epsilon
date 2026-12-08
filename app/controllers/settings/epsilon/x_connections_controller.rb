# frozen_string_literal: true

# OAuth 2.0 + PKCE flow for linking a user's X account (chapter 2).
# GET new      -> builds state + PKCE verifier (session) and redirects to X
# GET callback -> verifies state, exchanges the code, identifies the account
#                 via users/me (ownership proof), stores encrypted tokens
# DELETE       -> best-effort revocation + destroy (GDPR)
class Settings::Epsilon::XConnectionsController < Settings::BaseController
  before_action :require_not_suspended!
  before_action :require_allowed!

  def show
    @linkedin_connection = ::Epsilon::LinkedinConnection.find_by(account: current_account) if ::Epsilon::Linkedin.enabled?
    @youtube_connection  = ::Epsilon::YoutubeConnection.find_by(account: current_account) if ::Epsilon::Youtube.enabled?

    @connection = ::Epsilon::XConnection.find_by(account: current_account)

    # Unified product quota (one count across every bridge), grant-level caps.
    quota           = ::Epsilon::Bridge::Quota.new
    @sent_today     = quota.sent_today(current_account.id)
    @received_today = quota.received_today(current_account.id)
    @send_cap       = quota.send_cap(current_account.id)
    @receive_cap    = quota.receive_cap(current_account.id)
  end

  def new
    verifier = SecureRandom.urlsafe_base64(64)
    state    = SecureRandom.hex(16)

    session[:epsilon_x_verifier] = verifier
    session[:epsilon_x_state]    = state

    redirect_to ::Epsilon::X::OAuthFlow.authorize_url(
      redirect_uri: callback_url,
      state: state,
      code_challenge: code_challenge(verifier)
    ), allow_other_host: true
  end

  def update
    connection = ::Epsilon::XConnection.find_by!(account: current_account)
    connection.update!(connection_params)
    ::Epsilon::X::SubscriptionManager.sync!(connection)

    redirect_to settings_x_connection_path, notice: t('epsilon.x_connections.updated')
  end

  # Routing matrix: toggles ONE origin→destination ribbon. Each ribbon maps
  # to (destination toggle, accepted origin); a destination with no origin
  # left is switched off entirely.
  def flow
    case params[:id]
    when 'x_to_epsilon'
      toggle_receive!
    when 'epsilon_to_x'
      toggle_outbound!(::Epsilon::XConnection.find_by!(account: current_account), 'native')
    when 'epsilon_to_linkedin'
      toggle_outbound!(::Epsilon::LinkedinConnection.find_by!(account: current_account), 'native')
    when 'x_to_linkedin'
      toggle_outbound!(::Epsilon::LinkedinConnection.find_by!(account: current_account), 'x')
    when 'youtube_to_x'
      toggle_outbound!(::Epsilon::XConnection.find_by!(account: current_account), 'youtube')
    when 'youtube_to_linkedin'
      toggle_outbound!(::Epsilon::LinkedinConnection.find_by!(account: current_account), 'youtube')
    else
      return redirect_to settings_x_connection_path
    end

    redirect_to settings_x_connection_path, notice: t('epsilon.bridge_flows.flow_updated')
  end

  def callback
    return oauth_failed(:denied) if params[:error].present?

    verifier = session.delete(:epsilon_x_verifier)
    state    = session.delete(:epsilon_x_state)

    return oauth_failed(:state_mismatch) unless valid_state?(state)

    payload = ::Epsilon::X::OAuthFlow.exchange_code(code: params[:code].to_s, redirect_uri: callback_url, code_verifier: verifier.to_s)
    me      = ::Epsilon::X::Client.new(bearer: payload['access_token']).me

    link!(payload, me)
  rescue ::Epsilon::X::OAuthFlow::FlowError, ::Epsilon::X::Client::ApiError => e
    # Never leave an orphan grant alive: tokens obtained but not stored are
    # revoked on the spot.
    ::Epsilon::X::OAuthFlow.revoke(payload['access_token']) if payload.present?
    Rails.logger.error("[EPSILON X] OAuth linking failed for @#{current_account.username}: #{e.class} #{e.message}")
    oauth_failed(:exchange_failed)
  end

  def destroy
    connection = ::Epsilon::XConnection.find_by!(account: current_account)

    ::Epsilon::X::SubscriptionManager.unsubscribe!(connection)
    ::Epsilon::X::OAuthFlow.revoke(connection.access_token) if connection.oauth2?
    connection.destroy!

    Rails.logger.info("[EPSILON X] @#{current_account.username} unlinked X account @#{connection.x_username}")

    redirect_to settings_x_connection_path, notice: t('epsilon.x_connections.unlinked')
  end

  private

  # The "Linked accounts" page hosts every bridge: open if ANY of them is
  # enabled and granted.
  def require_allowed!
    not_found unless ::Epsilon::X.allowed_account?(current_account) || ::Epsilon::Linkedin.allowed_account?(current_account)
  end

  def link!(payload, me_payload)
    x_user_id = me_payload.dig('data', 'id')
    taken     = ::Epsilon::XConnection.find_by(x_user_id: x_user_id)

    # One X account can back only one Epsilon account (otherwise the receive
    # pipeline would duplicate the same content across profiles). The freshly
    # issued tokens are revoked: nothing kept, nothing orphaned.
    if taken.present? && taken.account_id != current_account.id
      ::Epsilon::X::OAuthFlow.revoke(payload['access_token'])
      return oauth_failed(:already_linked)
    end

    connection = ::Epsilon::XConnection.find_or_initialize_by(account: current_account)

    # Linking IS the intent: both directions start enabled (product decision,
    # 25/11/2026). A re-link keeps whatever the user had chosen.
    connection.assign_attributes(send_enabled: true, receive_enabled: true) if connection.new_record?

    connection.assign_attributes(
      x_user_id: x_user_id,
      access_token: payload['access_token'],
      refresh_token: payload['refresh_token'],
      token_expires_at: payload['expires_in'].to_i.seconds.from_now,
      status: :active,
      last_error: nil
    )
    connection.save!
    connection.refresh_profile!(me_payload)
    ::Epsilon::XOperationRollup.track!(connection.id, :profile_reads)

    # Initialize the receive cursor NOW (seconds), not at the next 5-min poll:
    # people link then immediately tweet to test — a tweet posted in that
    # window used to be swallowed as the no-backfill anchor. Semantics become
    # "everything posted after linking arrives".
    ::Epsilon::X::ReceiveWorker.perform_async(connection.id)

    # Real-time imports: attach the XAA post.create subscription right away
    # (no-op if the webhook is not registered; the fallback poll covers).
    ::Epsilon::X::SubscriptionManager.sync!(connection)

    Rails.logger.info("[EPSILON X] @#{current_account.username} linked X account @#{connection.x_username} (connection ##{connection.id})")

    redirect_to settings_x_connection_path, notice: t('epsilon.x_connections.linked', handle: connection.x_username)
  end

  def toggle_receive!
    connection = ::Epsilon::XConnection.find_by!(account: current_account)
    connection.update!(receive_enabled: !connection.receive_enabled)
    ::Epsilon::X::SubscriptionManager.sync!(connection)
  end

  def toggle_outbound!(connection, origin)
    origins = Array(connection.accepted_origins)
    origins = origins.include?(origin) ? origins - [origin] : origins + [origin]

    # The destination master switch follows its ribbons: at least one origin
    # flowing => on, none => off.
    connection.update!(accepted_origins: origins, send_enabled: origins.intersect?(relevant_origins_for(connection)))
  end

  # Origins that can actually flow today (youtube is announced, not live).
  def relevant_origins_for(connection)
    connection.is_a?(::Epsilon::LinkedinConnection) ? %w(native x youtube) : %w(native youtube)
  end

  def valid_state?(stored_state)
    stored_state.present? && ActiveSupport::SecurityUtils.secure_compare(stored_state, params[:state].to_s)
  end

  def code_challenge(verifier)
    Base64.urlsafe_encode64(OpenSSL::Digest::SHA256.digest(verifier), padding: false)
  end

  def callback_url
    callback_settings_x_connection_url
  end

  def connection_params
    params.require(:epsilon_x_connection).permit(:send_enabled, :receive_enabled)
  end

  def oauth_failed(reason)
    redirect_to settings_x_connection_path, flash: { error: t("epsilon.x_connections.#{reason}") }
  end
end
