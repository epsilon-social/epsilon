# frozen_string_literal: true

Fabricator('Epsilon::YoutubePostLink') do
  connection { Fabricate('Epsilon::YoutubeConnection') }
  direction :received
  status
  video_id { sequence(:epsilon_youtube_video) { |i| "VID_#{i}" } }
end
