# frozen_string_literal: true

Fabricator('Epsilon::XPostLink') do
  connection { Fabricate('Epsilon::XConnection') }
  direction :sent
  status
  tweet_id { sequence(:epsilon_x_tweet_id) { |i| 5_000_000 + i } }
end
