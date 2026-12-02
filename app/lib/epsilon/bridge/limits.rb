# frozen_string_literal: true

module Epsilon
  module Bridge
    # Single source of truth for every platform constraint the bridges
    # enforce. Workers and formatters delegate their constants here; the
    # compose UI receives the relevant subset through the initial state to
    # warn BEFORE posting (truncation, dropped images, video bounds).
    # All verified on the official docs (see docs/pont_videos.md and
    # docs/pont_linkedin_miroir.md).
    module Limits
      X = {
        text: {
          max: 280,
          premium_max: 25_000,
          url_weight: 23,
        },
        images: { max: 4 },
        video: {
          max_duration: 20.minutes.to_i,
          premium_max_duration: 125.minutes.to_i,
          max_size: 8.gigabytes,
        },
        poll: {
          max_options: 4,
          option_chars: 25,
          duration_minutes: 5..10_080,
          multiple: false,
        },
      }.freeze

      LINKEDIN = {
        text: { max: 3_000 },
        # LinkedIn accepts 20, Epsilon posts cap at 10 anyway.
        images: { max: 20 },
        video: {
          min_duration: 3,
          max_duration: 30.minutes.to_i,
          max_size: 500.megabytes,
        },
        poll: {
          max_options: 4,
          option_chars: 30,
          question_chars: 140,
          duration_days: [1, 3, 7, 14].freeze,
          multiple: false,
        },
      }.freeze

      # Epsilon's own bounds (native Mastodon config of this fork).
      EPSILON = {
        text: { max: 9_000 },
        images: { max: 10 },
        video: { max_size: 99.megabytes },
      }.freeze

      # The subset the compose UI needs to warn live. Flat, camelCased by
      # the serializer layer; durations in seconds.
      def self.compose_payload
        {
          x: {
            text_max: X[:text][:max],
            text_premium_max: X[:text][:premium_max],
            images_max: X[:images][:max],
            video_max_duration: X[:video][:max_duration],
            poll_max_options: X[:poll][:max_options],
            poll_option_chars: X[:poll][:option_chars],
          },
          linkedin: {
            text_max: LINKEDIN[:text][:max],
            images_max: LINKEDIN[:images][:max],
            video_min_duration: LINKEDIN[:video][:min_duration],
            video_max_duration: LINKEDIN[:video][:max_duration],
            poll_max_options: LINKEDIN[:poll][:max_options],
            poll_option_chars: LINKEDIN[:poll][:option_chars],
          },
        }
      end
    end
  end
end
