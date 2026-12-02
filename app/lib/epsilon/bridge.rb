# frozen_string_literal: true

module Epsilon
  # Shared backbone of the bridges (X, LinkedIn, …): cross-bridge concepts
  # that no single platform owns.
  module Bridge
    # Every origin a local status can have. A post's origin is carried by
    # its mapping rows (the same data that powers the anti-loop): a status
    # imported from X has a received XPostLink, a native post has none.
    ORIGINS = %w(native x linkedin youtube).freeze

    def self.origin_of(status)
      return 'x' if ::Epsilon::XPostLink.exists?(status_id: status.id, direction: :received)
      return 'linkedin' if ::Epsilon::LinkedinPostLink.exists?(status_id: status.id, direction: :received)

      'native'
    end
  end
end
