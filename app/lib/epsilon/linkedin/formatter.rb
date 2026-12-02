# frozen_string_literal: true

module Epsilon
  module Linkedin
    # Post text for LinkedIn: 3 000-char limit (most Epsilon posts fit whole),
    # links kept (free API, no URL surcharge unlike X), and the critical
    # LinkedIn quirk: `commentary` uses their "little text format" where a
    # set of reserved characters MUST be backslash-escaped or the API rejects
    # or mangles the post — parentheses in plain prose included.
    class Formatter
      CHAR_LIMIT = ::Epsilon::Bridge::Limits::LINKEDIN[:text][:max]

      SUFFIXES = {
        fr: '… (suite sur Epsilon social)',
        en: '… (more on Epsilon social)',
      }.freeze

      POLL_HEADERS = {
        fr: 'Sondage — votez sur Epsilon social :',
        en: 'Poll — vote on Epsilon social:',
      }.freeze

      RESERVED = %w(\\ | { } @ [ ] ( ) < > # * _ ~).freeze
      RESERVED_PATTERN = Regexp.union(RESERVED)

      class << self
        # include_poll: false when the worker sends a REAL LinkedIn poll —
        # the hard-text block only renders for non-convertible polls.
        def post_text(status, include_poll: true)
          text = status.text.to_s.strip
          text = [text, include_poll ? poll_block(status) : nil].compact_blank.join("\n\n")

          truncate(text, suffix_for(status))
        end

        # Escaping happens AFTER truncation decisions on the raw text would be
        # wrong (escapes count in the limit) — so truncate the escaped form.
        def escape(text)
          text.gsub(RESERVED_PATTERN) { |char| "\\#{char}" }
        end

        private

        def truncate(text, suffix)
          escaped = escape(text)
          return escaped if escaped.length <= CHAR_LIMIT

          escaped_suffix = escape(suffix)
          budget = CHAR_LIMIT - escaped_suffix.length
          kept = escaped[0...budget]

          # Never cut in the middle of an escape sequence.
          kept = kept.chomp('\\')

          boundary = kept.rindex(/\s/)
          kept = kept[...boundary] if boundary && boundary > kept.length / 2

          "#{kept.rstrip}#{escaped_suffix}"
        end

        # Hard-text fallback for polls the Posts API cannot represent
        # (multiple-choice, < 1 day left) — same approach as the X fallback.
        def poll_block(status)
          poll = status.preloadable_poll
          return nil if poll.nil?

          [POLL_HEADERS[language_key(status)], *poll.options.map { |option| "· #{option}" }].join("\n")
        end

        def suffix_for(status)
          SUFFIXES[language_key(status)]
        end

        def language_key(status)
          lang = (status.language.presence || status.account.user&.locale).to_s

          lang.blank? || lang.start_with?('fr') ? :fr : :en
        end
      end
    end
  end
end
