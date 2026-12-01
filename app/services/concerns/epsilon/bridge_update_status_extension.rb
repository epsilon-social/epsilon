# frozen_string_literal: true

# Propagates local status edits to bridged platforms (X Link mirror).
#
# Prepended BENEATH AiModerationUpdateStatusExtension on purpose: when a
# re-moderated edit is held, the AI extension skips `super` and this hook
# never fires — the release paths in MistralModerationWorker enqueue the
# propagation after approval instead. Here we only catch edits that
# broadcast immediately (clean edits, staff, AI disabled).
module Epsilon::BridgeUpdateStatusExtension
  private

  def broadcast_updates!
    super

    epsilon_enqueue_bridge_edit!
  end

  def epsilon_enqueue_bridge_edit!
    return unless @status.local?
    return unless ::Epsilon::LinkedinPostLink.exists?(status_id: @status.id, direction: :sent)

    ::Epsilon::Bridge::EditWorker.perform_async(@status.id)
  rescue => e
    # The bridges must never break the native edit pipeline.
    Rails.logger.error("[EPSILON BRIDGE] Failed to enqueue edit propagation for ##{@status.id}: #{e.class} #{e.message}")
  end
end
