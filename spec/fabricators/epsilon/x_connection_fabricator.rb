# frozen_string_literal: true

Fabricator('Epsilon::XConnection') do
  account
  x_user_id { sequence(:epsilon_x_user_id) { |i| 9_000_000 + i } }
  x_username { sequence(:epsilon_x_username) { |i| "xuser#{i}" } }
  send_enabled true
  receive_enabled true
  status :active
end
