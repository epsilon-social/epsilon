# frozen_string_literal: true

# LinkedIn linking flow (send side, app 1). Same shape as the X one minus
# PKCE (unsupported by LinkedIn) and minus revocation (no endpoint).
class Settings::Epsilon::LinkedinConnectionsController < Settings::BaseController
  before_action :require_not_suspended!
  before_action :require_allowed!

  def new
    state = SecureRandom.hex(16)
    session[:epsilon_linkedin_state] = state

    redirect_to ::Epsilon::Linkedin::OAuthFlow.authorize_url(redirect_uri: callback_url, state: state), allow_other_host: true
  end

  def callback
    return oauth_failed(:denied) if params[:error].present?

    state = session.delete(:epsilon_linkedin_state)
    return oauth_failed(:state_mismatch) unless state.present? && ActiveSupport::SecurityUtils.secure_compare(state, params[:state].to_s)

    payload = ::Epsilon::Linkedin::OAuthFlow.exchange_code(code: params[:code].to_s, redirect_uri: callback_url)
    me      = ::Epsilon::Linkedin::Client.new(payload['access_token']).userinfo

    link!(payload, me)
  rescue ::Epsilon::Linkedin::OAuthFlow::FlowError, ::Epsilon::Linkedin::Client::ApiError => e
    Rails.logger.error("[EPSILON LINKEDIN] OAuth linking failed for @#{current_account.username}: #{e.class} #{e.message}")
    oauth_failed(:exchange_failed)
  end

  def update
    connection = ::Epsilon::LinkedinConnection.find_by!(account: current_account)
    connection.update!(params.require(:epsilon_linkedin_connection).permit(:send_enabled))

    redirect_to settings_x_connection_path, notice: t('epsilon.linkedin_connections.updated')
  end

  def destroy
    connection = ::Epsilon::LinkedinConnection.find_by!(account: current_account)
    connection.destroy!

    Rails.logger.info("[EPSILON LINKEDIN] @#{current_account.username} unlinked LinkedIn account")

    redirect_to settings_x_connection_path, notice: t('epsilon.linkedin_connections.unlinked')
  end

  private

  def require_allowed!
    not_found unless ::Epsilon::Linkedin.allowed_account?(current_account)
  end

  def link!(payload, me_payload)
    member_id = me_payload['sub'].to_s
    taken     = ::Epsilon::LinkedinConnection.find_by(linkedin_member_id: member_id)

    return oauth_failed(:already_linked) if taken.present? && taken.account_id != current_account.id

    connection = ::Epsilon::LinkedinConnection.find_or_initialize_by(account: current_account)
    connection.assign_attributes(send_enabled: true) if connection.new_record?
    connection.assign_attributes(
      linkedin_member_id: member_id,
      linkedin_name: me_payload['name'].to_s,
      access_token: payload['access_token'],
      token_expires_at: payload['expires_in'].to_i.seconds.from_now,
      status: :active,
      last_error: nil
    )
    connection.save!

    Rails.logger.info("[EPSILON LINKEDIN] @#{current_account.username} linked LinkedIn member #{member_id} (connection ##{connection.id})")

    redirect_to settings_x_connection_path, notice: t('epsilon.linkedin_connections.linked', name: connection.linkedin_name)
  end

  def callback_url
    callback_settings_linkedin_connection_url
  end

  def oauth_failed(reason)
    redirect_to settings_x_connection_path, flash: { error: t("epsilon.linkedin_connections.#{reason}") }
  end
end
