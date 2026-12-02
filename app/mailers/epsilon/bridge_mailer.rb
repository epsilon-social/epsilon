# frozen_string_literal: true

module Epsilon
  # Operational alerts of the bridges (fully sidecar — own templates, no
  # core mailer touched): global cap approaching, burst auto-freezes.
  class BridgeMailer < ApplicationMailer
    # Mails to end users get the branded template; admin alerts stay plain.
    USER_FACING = %w(connection_frozen video_not_published).freeze

    # User-facing mail: the Epsilon-branded template (rebranded core
    # `mailer` layout — referencing it from a sidecar mailer is consuming
    # native code, not modifying it). Admin alerts: plain text, same
    # convention as the native admin mails.
    layout :choose_layout

    helper :accounts
    helper :application
    helper :formatting
    helper :instance
    helper :routing

    before_action { @me = params[:recipient] }
    before_action :set_instance

    default to: -> { @me.user_email }

    around_action :set_locale

    # To admins: the global daily ops cap crossed 80% — raise it from the
    # bridges dashboard or investigate who is burning it.
    def global_cap_alert(current, cap)
      @current = current
      @cap     = cap

      mail subject: default_i18n_subject(instance: @instance, current: current, cap: cap)
    end

    # To the affected user: their bridges are paused for an hour.
    def connection_frozen(direction)
      @direction = direction

      mail subject: default_i18n_subject(instance: @instance)
    end

    # To the author: their video could not be published on a platform
    # (product decision: no degraded text-only copy, tell them why).
    def video_not_published(platform, reason)
      @platform = platform
      @reason   = reason

      mail subject: default_i18n_subject(platform: platform)
    end

    # To admins: which account tripped the burst detector.
    def connection_frozen_admin(offender, direction)
      @offender  = offender
      @direction = direction

      mail subject: default_i18n_subject(instance: @instance, username: @offender.username)
    end

    private

    def set_instance
      @instance = Rails.configuration.x.local_domain
    end

    def set_locale(&block)
      locale_for_account(@me, &block)
    end

    def choose_layout
      USER_FACING.include?(action_name) ? 'mailer' : 'admin_mailer'
    end
  end
end
