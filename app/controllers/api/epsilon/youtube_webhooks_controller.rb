# frozen_string_literal: true

# Public WebSub endpoint for YouTube channel feeds. GET answers the hub's
# subscription challenge; POST receives the signed Atom entry and only
# *triggers* the import worker (trigger-not-source-of-truth, like the X
# webhook). A forged-but-unsigned POST is rejected; a signed one can at
# most cause an idempotent import of a real public video.
class Api::Epsilon::YoutubeWebhooksController < Api::BaseController
  skip_before_action :require_authenticated_user!
  skip_before_action :require_not_suspended!

  def receive
    if params['hub.challenge'].present?
      render plain: params['hub.challenge']
    elsif request.post?
      handle_notification
    else
      head 400
    end
  end

  private

  def handle_notification
    unless valid_signature?
      Rails.logger.warn("[EPSILON YOUTUBE] Webhook with invalid signature from #{request.remote_ip}")
      return head 401
    end

    trigger_import! if ::Epsilon::Youtube.enabled?
    head 200
  end

  # WebSub signs the raw body with the subscription secret. Google's hub
  # uses X-Hub-Signature: sha1=<hex>.
  def valid_signature?
    header = request.headers['X-Hub-Signature'].to_s
    algo, signature = header.split('=', 2)
    return false if algo != 'sha1' || signature.blank?

    expected = OpenSSL::HMAC.hexdigest('SHA1', ::Epsilon::Youtube::Subscriber.secret, request.raw_post)
    ActiveSupport::SecurityUtils.secure_compare(expected, signature)
  end

  def trigger_import!
    video_id, channel_id, title = parse_atom(request.raw_post)
    return if video_id.blank? || channel_id.blank?

    connection = ::Epsilon::YoutubeConnection.receivable.find_by(channel_id: channel_id)
    return if connection.nil?

    ::Epsilon::Youtube::ReceiveWorker.perform_async(connection.id, video_id, title)
  end

  # Minimal Atom parse: the feed entry carries yt:videoId, yt:channelId and
  # the title. Regex kept deliberately tiny and tolerant (no XML dep on the
  # request path).
  def parse_atom(body)
    video_id   = body[%r{<yt:videoId>([^<]+)</yt:videoId>}, 1]
    channel_id = body[%r{<yt:channelId>([^<]+)</yt:channelId>}, 1]
    title      = body[%r{<title>([^<]*)</title>}, 1]
    [video_id, channel_id, title&.strip]
  end
end
