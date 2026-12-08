# frozen_string_literal: true

Fabricator('Epsilon::YoutubeConnection') do
  account
  channel_id { sequence(:epsilon_youtube_channel) { |i| "UC_channel_#{i}" } }
  channel_title { sequence(:epsilon_youtube_title) { |i| "Channel #{i}" } }
  status :active
end
