# frozen_string_literal: true

# == Schema Information
#
# Table name: epsilon_youtube_post_links
#
#  id                            :bigint(8)        not null, primary key
#  direction                     :integer          default("received"), not null
#  created_at                    :datetime         not null
#  updated_at                    :datetime         not null
#  epsilon_youtube_connection_id :bigint(8)        not null
#  status_id                     :bigint(8)
#  video_id                      :string           not null
#
module Epsilon
  # Maps a YouTube video to the Epsilon status it was imported as. The
  # unique video_id index makes the WebSub/RSS pipeline idempotent (the
  # hub re-pushes on title edits and the poll overlaps the push).
  class YoutubePostLink < ApplicationRecord
    self.table_name = 'epsilon_youtube_post_links'

    belongs_to :connection, class_name: 'Epsilon::YoutubeConnection', foreign_key: :epsilon_youtube_connection_id, inverse_of: :post_links
    belongs_to :status, optional: true

    enum :direction, { received: 0 }, prefix: true

    validates :video_id, presence: true, uniqueness: true
  end
end
