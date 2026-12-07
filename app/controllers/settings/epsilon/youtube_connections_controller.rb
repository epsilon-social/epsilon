# frozen_string_literal: true

# Links a YouTube channel (receive-only) to the current account. Google
# OAuth proves ownership; if the account owns several channels, the user
# picks which one to mirror. WebSub subscription is handled in chapter 2.
class Settings::Epsilon::YoutubeConnectionsController < Settings::BaseController
  before_action :require_not_suspended!
  before_action :require_allowed!

  def new
    state = SecureRandom.hex(16)
    session[:epsilon_youtube_state] = state

    redirect_to ::Epsilon::Youtube::OAuthFlow.authorize_url(redirect_uri: callback_url, state: state), allow_other_host: true
  end

  def callback
    return oauth_failed(:denied) if params[:error].present?
    return oauth_failed(:state_mismatch) unless valid_state?(session.delete(:epsilon_youtube_state))

    channels = ::Epsilon::Youtube::OAuthFlow.owned_channels(code: params[:code].to_s, redirect_uri: callback_url)
    return oauth_failed(:no_channel) if channels.empty?

    if channels.size == 1
      link!(channels.first)
    else
      # Several owned channels: let the user choose which to mirror.
      session[:epsilon_youtube_channels] = channels
      redirect_to choose_settings_youtube_connection_path
    end
  rescue ::Epsilon::Youtube::OAuthFlow::FlowError => e
    Rails.logger.error("[EPSILON YOUTUBE] OAuth linking failed for @#{current_account.username}: #{e.message}")
    oauth_failed(:exchange_failed)
  end

  def choose
    @channels = session[:epsilon_youtube_channels]
    redirect_to settings_youtube_connection_path if @channels.blank?
  end

  def create
    channels = session[:epsilon_youtube_channels] || []
    channel  = channels.find { |item| item['id'] == params[:channel_id] }
    return oauth_failed(:no_channel) if channel.nil?

    session.delete(:epsilon_youtube_channels)
    link!(channel.symbolize_keys)
  end

  def destroy
    connection = ::Epsilon::YoutubeConnection.find_by!(account: current_account)
    ::Epsilon::Youtube::Subscriber.unsubscribe!(connection) if defined?(::Epsilon::Youtube::Subscriber)
    connection.destroy!

    redirect_to settings_x_connection_path, notice: t('epsilon.youtube_connections.unlinked')
  end

  private

  def require_allowed!
    not_found unless ::Epsilon::Youtube.allowed_account?(current_account) ||
                     ::Epsilon::X.allowed_account?(current_account) ||
                     ::Epsilon::Linkedin.allowed_account?(current_account)
  end

  def link!(channel)
    taken = ::Epsilon::YoutubeConnection.find_by(channel_id: channel[:id])
    return oauth_failed(:already_linked) if taken.present? && taken.account_id != current_account.id

    connection = ::Epsilon::YoutubeConnection.find_or_initialize_by(account: current_account)
    connection.assign_attributes(channel_id: channel[:id], channel_title: channel[:title].to_s, status: :active, last_error: nil)
    connection.save!

    ::Epsilon::Youtube::Subscriber.subscribe!(connection) if defined?(::Epsilon::Youtube::Subscriber)

    Rails.logger.info("[EPSILON YOUTUBE] @#{current_account.username} linked channel #{channel[:id]}")
    redirect_to settings_x_connection_path, notice: t('epsilon.youtube_connections.linked', channel: connection.channel_title)
  end

  def valid_state?(stored)
    stored.present? && ActiveSupport::SecurityUtils.secure_compare(stored, params[:state].to_s)
  end

  def callback_url
    callback_settings_youtube_connection_url
  end

  def oauth_failed(reason)
    redirect_to settings_x_connection_path, flash: { error: t("epsilon.youtube_connections.#{reason}") }
  end
end
