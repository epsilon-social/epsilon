# frozen_string_literal: true

# Public endpoint of the X Activity API webhook. GET answers the CRC
# challenge (stateless HMAC); POST verifies the delivery signature then only
# *triggers* the existing ReceiveWorker for matching linked accounts. Events
# are never trusted as content — the worker re-reads the timeline with
# since_id — so a duplicated or even forged-but-signed event can cause
# nothing but an idempotent poll.
class Api::Epsilon::XWebhooksController < Api::BaseController
  # Machine-to-machine endpoint: X calls it unauthenticated, authenticity is
  # the HMAC signature.
  skip_before_action :require_authenticated_user!
  skip_before_action :require_not_suspended!

  # Keys collected from event payloads; the exact XAA shape is loosely
  # documented, so the whole tree is walked instead of hardcoding a path.
  USER_ID_KEYS = %w(user_id author_id).freeze

  def receive
    if crc_request?
      render json: { response_token: ::Epsilon::X::WebhookSignature.crc_response_token(params[:crc_token].to_s) }
    elsif request.post?
      handle_delivery
    else
      head 400
    end
  end

  private

  def crc_request?
    request.get? && params[:crc_token].present?
  end

  def handle_delivery
    unless ::Epsilon::X::WebhookSignature.valid?(request.raw_post, delivery_signature)
      Rails.logger.warn("[EPSILON X] Webhook delivery with invalid signature from #{request.remote_ip}")
      return head 401
    end

    # Kill-switch OFF: acknowledge silently so X keeps the webhook valid
    # during a voluntary pause, but trigger nothing.
    trigger_polls! if ::Epsilon::X.enabled?

    head 200
  end

  def delivery_signature
    request.headers[::Epsilon::X::WebhookSignature::HEADER].presence ||
      request.headers[::Epsilon::X::WebhookSignature::LEGACY_HEADER]
  end

  def trigger_polls!
    user_ids  = extract_user_ids(parsed_payload)
    triggered = 0

    # Unknown ids simply match no connection: silent 200, no oracle for
    # scanners probing which accounts are linked.
    ::Epsilon::XConnection.receivable.where(x_user_id: user_ids).find_each do |connection|
      # Measured on preprod (01/12): the event arrives seconds after the
      # tweet, but user_tweets (search-index backed) does not expose a
      # fresh tweet yet — an instant poll comes back empty. Ladder of
      # retries across the index lag: empty polls are free and the billed
      # read happens exactly once (cursor), so extra rungs cost nothing.
      [5, 20, 90].each do |delay|
        ::Epsilon::X::ReceiveWorker.perform_in(delay.seconds, connection.id)
      end
      # Billed $0 today, announced $0.005 by the grid: counted in the
      # ledger so a silent billing activation is detectable by invoice
      # reconciliation (see TARIFFS_USD).
      ::Epsilon::XOperationRollup.track!(connection.id, :webhook_events)
      triggered += 1
    end

    # XAA payload shapes are loosely documented: a SIGNED delivery matching
    # nothing is diagnostic gold (events are public data, safe to log).
    Rails.logger.info("[EPSILON X] Webhook delivery matched no connection: #{request.raw_post.truncate(600)}") if triggered.zero?
  end

  def parsed_payload
    JSON.parse(request.raw_post)
  rescue JSON::ParserError
    {}
  end

  def extract_user_ids(node, found = Set.new)
    case node
    when Hash
      node.each do |key, value|
        if USER_ID_KEYS.include?(key) && !value.is_a?(Enumerable)
          found << value.to_s.to_i
        else
          extract_user_ids(value, found)
        end
      end
    when Array
      node.each { |item| extract_user_ids(item, found) }
    end

    found.delete(0)
    found
  end
end
