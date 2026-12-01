# frozen_string_literal: true

# Mirrors local deletions on bridged platforms (X Link mirror): a deleted
# Epsilon post must not survive as an orphan copy on X or LinkedIn. The
# decision is captured BEFORE the native removal runs; the worker operates
# on the mapping rows, which outlive the status row.
module Epsilon::BridgeRemoveStatusExtension
  def call(status, **options)
    mirror_deletion = epsilon_bridged_status?(status)

    super.tap do
      ::Epsilon::Bridge::DeleteWorker.perform_async(status.id) if mirror_deletion
    end
  end

  private

  def epsilon_bridged_status?(status)
    status.local? && (
      ::Epsilon::XPostLink.exists?(status_id: status.id, direction: :sent) ||
      ::Epsilon::LinkedinPostLink.exists?(status_id: status.id, direction: :sent)
    )
  rescue => e
    Rails.logger.error("[EPSILON BRIDGE] Bridged-status check failed for ##{status.id}: #{e.class} #{e.message}")
    false
  end
end
