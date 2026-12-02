# frozen_string_literal: true

module Epsilon
  module X
    # Imports new tweets from one linked X account onto its Epsilon account.
    #
    # Imported statuses are created through the standard PostStatusService:
    # they go through AI moderation and categorization like any local post —
    # content coming from X does not bypass Epsilon rules (it may well end up
    # pending_ai or rejected, which is the expected behaviour).
    class ReceiveWorker
      include Sidekiq::Worker

      sidekiq_options queue: 'epsilon_x', retry: 1

      # Epsilon statuses cap at 9 000 chars; an X Premium tweet can reach
      # 25 000. Rare, but PostStatusService would reject it outright.
      EPSILON_MAX_CHARS = 9_000

      # Manual-mirror reconciliation: 48h window, newest 30 statuses — wide
      # enough for "relay failed, user reposted by hand", narrow enough to
      # keep coincidence false-positives unlikely. Truncated relays are
      # matched by prefix (formatter suffixes stripped).
      MIRROR_WINDOW   = 48.hours
      MIRROR_SUFFIXES = [Epsilon::X::Formatter::SUFFIXES.values, Epsilon::Linkedin::Formatter::SUFFIXES.values].flatten.freeze

      def perform(connection_id)
        return unless Epsilon::X.enabled?
        return if Epsilon::Bridge.dev_muted?

        @connection = Epsilon::XConnection.receivable.find_by(id: connection_id)
        return if @connection.nil?
        # Frozen (burst detector): skip everything, including billed calls.
        return if Epsilon::Bridge::Burst.new.frozen?(@connection.account_id)

        refresh_profile! if @connection.profile_stale?

        if @connection.last_received_tweet_id.nil?
          initialize_cursor!
        else
          import_new_tweets!
        end
      rescue Client::ApiError => e
        handle_api_error(e)
      rescue TokenRefresher::RefreshError => e
        raise e unless @connection.reload.status_revoked?

        Rails.logger.error("[EPSILON X] Connection ##{@connection.id} revoked, polling dropped")
      end

      private

      # First run after linking: anchor the cursor on the most recent tweet
      # WITHOUT importing anything. There is never a history backfill — only
      # tweets posted after the link flows through the bridge (the Migration
      # product covers history, with backdating, separately).
      def initialize_cursor!
        response = @connection.client.user_tweets(@connection.x_user_id, max_results: 5)
        tweets   = response['data'] || []
        budget.track!(@connection, :received, operations: tweets.size) if tweets.any?

        newest_id = tweets.first&.dig('id') || 1
        @connection.update!(last_received_tweet_id: newest_id)

        Rails.logger.info("[EPSILON X] Connection ##{@connection.id} cursor initialized at #{newest_id}, no backfill")
      end

      def import_new_tweets!
        return if budget.over_global_cap?

        response = @connection.client.user_tweets(@connection.x_user_id, since_id: @connection.last_received_tweet_id)
        tweets   = response['data'] || []
        return if tweets.empty?

        # Every returned tweet is billed, imported or not.
        budget.track!(@connection, :received, operations: tweets.size)

        media_index = (response.dig('includes', 'media') || []).index_by { |media| media['media_key'] }
        poll_index  = (response.dig('includes', 'polls') || []).index_by { |poll| poll['id'] }

        # The API returns newest first; import oldest first so the cursor can
        # advance monotonically and a cap break resumes where it stopped.
        tweets.reverse_each do |tweet|
          # Unified product quota (account-level, shared across bridges);
          # an already-counted tweet passes (idempotent retries).
          if quota.over_receive_cap?(@connection.account_id, member: tweet['id'])
            Rails.logger.warn("[EPSILON X] Daily receive quota reached for account ##{@connection.account_id}, resuming next run")
            break
          end

          import_tweet!(tweet, media_index, poll_index)
        end
      end

      def import_tweet!(tweet, media_index, poll_index)
        tweet_id = tweet['id'].to_i

        # Anti-loop (tweets we sent) + idempotence (tweets already imported)
        # + edits: every X edit mints a NEW tweet id, so the lookup covers
        # the full edit chain — without it, an edited version of a known
        # tweet would re-import as a duplicate.
        link = known_link(tweet, tweet_id)
        if link
          handle_known_tweet!(link, tweet, tweet_id)
          advance_cursor!(tweet_id)
          return
        end

        poll = tweet_poll(tweet, poll_index)
        epsilon_poll = importable_poll(poll)
        text      = import_text(tweet, poll, as_text: epsilon_poll.nil?)
        media_ids = epsilon_poll ? [] : import_media(tweet, media_index)
        return advance_cursor!(tweet_id) if text.blank? && media_ids.empty?

        # Reconciliation: a tweet matching a RECENT local post by the same
        # account is the user's MANUAL mirror (typically after a failed
        # video relay, where our own mail suggests reposting directly).
        # Recording the missing mapping instead of importing prevents the
        # duplicate — and makes edits/deletions propagate to that copy.
        if (mirror = manual_mirror_of(text))
          Epsilon::XPostLink.create!(connection: @connection, direction: :sent, status_id: mirror.id, tweet_id: tweet_id)
          advance_cursor!(tweet_id)
          Rails.logger.info("[EPSILON X] Tweet ##{tweet_id} reconciled as manual mirror of status ##{mirror.id}")
          return
        end

        status = PostStatusService.new.call(
          @connection.account,
          text: text,
          media_ids: media_ids,
          poll: epsilon_poll,
          # Protected X timeline => followers-only on Epsilon (no leak).
          visibility: @connection.import_visibility,
          # X's sensitivity flag maps to Mastodon's sensitive flag.
          sensitive: tweet['possibly_sensitive'] == true,
          language: presentable_language(tweet['lang'])
        )

        Epsilon::XPostLink.create!(connection: @connection, direction: :received, status_id: status.id, tweet_id: tweet_id)
        quota.track_received!(@connection.account_id, tweet_id)
        advance_cursor!(tweet_id)

        Rails.logger.info("[EPSILON X] Imported tweet ##{tweet_id} as status ##{status.id}")
      rescue ActiveRecord::RecordNotUnique
        advance_cursor!(tweet_id)
      end

      def manual_mirror_of(tweet_text)
        normalized = normalize_for_mirror(tweet_text)
        return nil if normalized.blank?

        prefix = MIRROR_SUFFIXES.reduce(normalized) { |text, suffix| text.delete_suffix(normalize_for_mirror(suffix)) }

        @connection.account.statuses.where(reblog_of_id: nil)
          .where(created_at: MIRROR_WINDOW.ago..)
          .order(id: :desc).limit(30)
          .find do |status|
          candidate = normalize_for_mirror(status.text)
          candidate == normalized || (prefix != normalized && candidate.start_with?(prefix))
        end
      end

      def normalize_for_mirror(text)
        text.to_s.downcase.gsub(/\s+/, ' ').strip
      end

      def advance_cursor!(tweet_id)
        @connection.update!(last_received_tweet_id: tweet_id) if tweet_id > @connection.last_received_tweet_id.to_i
      end

      def known_link(tweet, tweet_id)
        chain = (tweet['edit_history_tweet_ids'] || []).map(&:to_i) | [tweet_id]
        Epsilon::XPostLink.find_by(tweet_id: chain)
      end

      # A known tweet showing up again is either the same version
      # (idempotence: no-op) or an edited one. Edits of imported posts are
      # propagated; edits of posts WE sent only re-anchor the mapping — no
      # back-propagation, that would reopen the loop the mapping breaks.
      def handle_known_tweet!(link, tweet, tweet_id)
        return if link.tweet_id == tweet_id

        apply_edit!(link, tweet) if link.direction_received?
        link.update!(tweet_id: tweet_id)
      end

      # Text-only propagation (X cannot edit polls; media stay as imported).
      # Re-moderation is automatic: AiModerationUpdateStatusExtension flips
      # the edited status back to pending_ai and re-runs Mistral.
      def apply_edit!(link, tweet)
        status = link.status
        return if status.nil?

        UpdateStatusService.new.call(
          status,
          @connection.account_id,
          text: import_text(tweet, nil, as_text: false),
          sensitive: tweet['possibly_sensitive'] == true
        )

        Rails.logger.info("[EPSILON X] Edited tweet ##{tweet['id']} propagated to status ##{status.id}")
      rescue UpdateStatusService::NoChangesSubmittedError
        nil
      end

      def tweet_poll(tweet, poll_index)
        poll_ids = tweet.dig('attachments', 'poll_ids') || []
        poll_ids.filter_map { |id| poll_index[id] }.first
      end

      # An open X poll becomes a REAL Epsilon poll (X constraints are a strict
      # subset of Mastodon's: <= 4 options, 25 chars, single-choice). A closed
      # or near-expiry poll falls back to hard text. Votes are never synced.
      def importable_poll(poll)
        return nil if poll.nil? || poll['voting_status'] != 'open'

        remaining = (Time.zone.parse(poll['end_datetime'].to_s) - Time.current).to_i
        return nil if remaining < 5.minutes.to_i

        {
          options: (poll['options'] || []).map { |option| option['label'].to_s },
          expires_in: remaining,
          multiple: false,
        }
      rescue ArgumentError, TypeError
        nil
      end

      # Hard-text fallback for closed polls (as_text) — the question is the
      # tweet text, choices listed below.
      def import_text(tweet, poll, as_text:)
        text = expand_text(tweet)

        if poll && as_text
          header  = tweet['lang'].to_s.start_with?('fr') ? 'Sondage publié sur X :' : 'Poll published on X:'
          options = (poll['options'] || []).map { |option| "· #{option['label']}" }
          text    = [text, [header, *options].join("\n")].compact_blank.join("\n\n")
        end

        text.truncate(EPSILON_MAX_CHARS, omission: '…')
      end

      # Tweets carry t.co shorteners; swap in the expanded URL, and drop the
      # trailing t.co that points at the tweet's own attached media.
      def expand_text(tweet)
        text = tweet['text'].to_s

        (tweet.dig('entities', 'urls') || []).each do |entity|
          replacement = entity['display_url'].to_s.start_with?('pic.') ? '' : entity['expanded_url'].to_s
          text = text.gsub(entity['url'].to_s, replacement)
        end

        text.strip
      end

      def import_media(tweet, media_index)
        keys = tweet.dig('attachments', 'media_keys') || []

        keys.filter_map { |key| media_index[key] }
          .select { |media| media['type'] == 'photo' && media['url'].present? }
          .first(4)
          .filter_map { |media| download_attachment(media) }
      end

      def download_attachment(media)
        response = HTTP.timeout(connect: 10, read: 30).get(media['url'])
        return nil unless response.status.success?

        attachment = nil

        Tempfile.create(binmode: true) do |file|
          file.write(response.body.to_s)
          file.rewind
          attachment = @connection.account.media_attachments.create!(file: file, description: media['alt_text'])
        end

        attachment.id
      rescue HTTP::Error, ActiveRecord::RecordInvalid => e
        Rails.logger.warn("[EPSILON X] Media import failed (#{media['media_key']}): #{e.message}")
        nil
      end

      # Weekly users/me refresh (~0.01 $): keeps premium status current for
      # the send-side truncation and follows handle renames.
      def refresh_profile!
        @connection.refresh_profile!(@connection.client.me)
        ::Epsilon::XOperationRollup.track!(@connection.id, :profile_reads)
      rescue Client::ApiError => e
        Rails.logger.warn("[EPSILON X] Profile refresh failed for ##{@connection.id}: #{e.message}")
      end

      def presentable_language(lang)
        lang.presence unless ['und', 'zxx'].include?(lang)
      end

      def handle_api_error(error)
        if error.unauthorized?
          @connection.mark_error!(error.message)
          Rails.logger.error("[EPSILON X] Connection ##{@connection.id} unauthorized, disabled")
        else
          raise error
        end
      end

      def budget
        @budget ||= Budget.new
      end

      def quota
        @quota ||= Epsilon::Bridge::Quota.new
      end
    end
  end
end
