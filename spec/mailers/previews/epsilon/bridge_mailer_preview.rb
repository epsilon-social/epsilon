# frozen_string_literal: true

# Preview all emails at http://localhost:3000/rails/mailers/epsilon/bridge_mailer

module Epsilon
  class BridgeMailerPreview < ActionMailer::Preview
    def global_cap_alert
      ::Epsilon::BridgeMailer.with(recipient: Account.local.first).global_cap_alert(82, 100)
    end

    def connection_frozen
      ::Epsilon::BridgeMailer.with(recipient: Account.local.first).connection_frozen('sent')
    end

    def connection_frozen_admin
      ::Epsilon::BridgeMailer.with(recipient: Account.local.first).connection_frozen_admin(Account.local.last, 'received')
    end
  end
end
