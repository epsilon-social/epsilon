# frozen_string_literal: true

# Exposes the user's bridge state + the platform limits to the web app, so
# the compose UI can warn BEFORE posting (truncation on X, dropped images,
# video bounds) — prevention over failure mails.
module Epsilon::InitialStateBridgesExtension
  extend ActiveSupport::Concern

  included do
    attribute :epsilon_bridges
  end

  def epsilon_bridges
    account = object.current_account

    {
      x: x_bridge_state(account),
      linkedin: linkedin_bridge_state(account),
      limits: ::Epsilon::Bridge::Limits.compose_payload,
    }
  end

  private

  def x_bridge_state(account)
    connection = account && ::Epsilon::X.enabled? ? ::Epsilon::XConnection.find_by(account: account) : nil
    return { linked: false } if connection.nil? || !connection.status_active?

    {
      linked: true,
      sending: connection.send_enabled && connection.accepts_origin?('native'),
      premium: connection.premium?,
    }
  end

  def linkedin_bridge_state(account)
    connection = account && ::Epsilon::Linkedin.enabled? ? ::Epsilon::LinkedinConnection.find_by(account: account) : nil
    return { linked: false } if connection.nil? || !connection.status_active?

    {
      linked: true,
      sending: connection.send_enabled && connection.accepts_origin?('native'),
    }
  end
end
