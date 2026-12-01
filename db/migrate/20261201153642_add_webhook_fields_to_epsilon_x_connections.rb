# frozen_string_literal: true

class AddWebhookFieldsToEpsilonXConnections < ActiveRecord::Migration[8.1]
  def change
    # XAA post.create subscription attached to this connection: the id is
    # needed for targeted unsubscribe, the timestamp for admin diagnostics.
    add_column :epsilon_x_connections, :x_subscription_id, :string
    add_column :epsilon_x_connections, :webhook_subscribed_at, :datetime
  end
end
