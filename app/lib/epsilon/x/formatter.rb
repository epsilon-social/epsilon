# frozen_string_literal: true

module Epsilon
  module X
    # Turns a local status into tweet text.
    #
    # Product decision (24/11/2026): URLs are KEPT — many Epsilon users post
    # links, so the bridge forwards them even though X bills a post containing
    # a URL at 0.20 $ instead of 0.015 $. The cost impact is bounded by the
    # daily caps.
    #
    # Weighted truncation: X counts most Latin text as 1, emoji/CJK as 2, and
    # any URL as a flat 23 (t.co wrapping) whatever its real length. A naive
    # String#length gets tweets rejected or overpays truncation.
    class Formatter
      TWEET_WEIGHT_LIMIT = Epsilon::Bridge::Limits::X[:text][:max]
      # X Premium / Verified Orgs: 25 000 chars — above Epsilon's 9 000 cap,
      # so premium-linked accounts are effectively never truncated.
      PREMIUM_WEIGHT_LIMIT = Epsilon::Bridge::Limits::X[:text][:premium_max]
      SAFETY_MARGIN      = 5
      URL_WEIGHT         = Epsilon::Bridge::Limits::X[:text][:url_weight]

      SUFFIXES = {
        fr: '… (suite sur Epsilon social)',
        en: '… (more on Epsilon social)',
      }.freeze

      POLL_HEADERS = {
        fr: 'Sondage — votez sur Epsilon social :',
        en: 'Poll — vote on Epsilon social:',
      }.freeze

      URL_PATTERN = %r{https?://\S+}

      # Code point ranges X counts as weight 1; everything else counts 2.
      LIGHT_RANGES = [
        0x0000..0x10FF,
        0x2000..0x200D,
        0x2010..0x201F,
        0x2032..0x2037,
      ].freeze

      class << self
        # Local statuses keep the raw source in Status#text (URLs, #tags and
        # @mentions as typed) — no HTML stripping needed on the send path.
        # include_poll: false when the caller sends the poll as a REAL X poll
        # (the hard-text block is then the fallback, not the default).
        def tweet_text(status, premium: false, include_poll: true)
          text = status.text.to_s
          text = text.gsub(/[ \t]+/, ' ')
          text = text.gsub(/\n{3,}/, "\n\n").strip
          text = [text, poll_block(status)].compact_blank.join("\n\n") if include_poll

          limit = premium ? PREMIUM_WEIGHT_LIMIT : TWEET_WEIGHT_LIMIT

          truncate_weighted(text, suffix_for(status), limit)
        end

        def weighted_length(text)
          tokenize(text).sum do |type, value|
            type == :url ? URL_WEIGHT : value.each_char.sum { |char| char_weight(char) }
          end
        end

        private

        # Polls cannot be created through the X API: render them as hard text
        # (question is the status text, choices listed, CTA back to Epsilon).
        def poll_block(status)
          poll = status.preloadable_poll
          return nil if poll.nil?

          [POLL_HEADERS[language_key(status)], *poll.options.map { |option| "· #{option}" }].join("\n")
        end

        def suffix_for(status)
          SUFFIXES[language_key(status)]
        end

        # Post language first, then the author's locale, French by default
        # (Epsilon is French-first). Anything explicitly non-French gets
        # English.
        def language_key(status)
          lang = (status.language.presence || status.account.user&.locale).to_s

          lang.blank? || lang.start_with?('fr') ? :fr : :en
        end

        def truncate_weighted(text, suffix, limit)
          return text if weighted_length(text) <= limit

          budget = limit - weighted_length(suffix) - SAFETY_MARGIN
          kept = +''
          used = 0

          tokenize(text).each do |type, value|
            if type == :url
              # URLs are atomic: they fit whole (weight 23) or are dropped
              # entirely — a truncated URL is worse than no URL.
              break if used + URL_WEIGHT > budget

              kept << value
              used += URL_WEIGHT
            else
              value.each_char do |char|
                weight = char_weight(char)
                return finalize(kept, suffix) if used + weight > budget

                kept << char
                used += weight
              end
            end
          end

          finalize(kept, suffix)
        end

        # Cut at a word boundary when one exists reasonably close. Safe for
        # URLs: they contain no whitespace, so a whitespace boundary can drop
        # a trailing URL but never split one.
        def finalize(kept, suffix)
          boundary = kept.rindex(/\s/)
          kept = kept[...boundary] if boundary && boundary > kept.length / 2

          "#{kept.rstrip}#{suffix}"
        end

        def tokenize(text)
          text.split(/(#{URL_PATTERN})/o).filter_map do |part|
            next if part.empty?

            part.match?(/\A#{URL_PATTERN}\z/o) ? [:url, part] : [:text, part]
          end
        end

        def char_weight(char)
          codepoint = char.ord
          LIGHT_RANGES.any? { |range| range.cover?(codepoint) } ? 1 : 2
        end
      end
    end
  end
end
