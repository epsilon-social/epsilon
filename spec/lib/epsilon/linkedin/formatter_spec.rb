# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::Linkedin::Formatter do
  def status_with(text, language: 'fr', poll: nil)
    account = instance_double(Account, user: nil)

    instance_double(Status, text: text, language: language, account: account, preloadable_poll: poll)
  end

  describe '.post_text' do
    it 'escapes LinkedIn little-format reserved characters' do
      text = described_class.post_text(status_with('Hello (world) #tag @you *bold*'))

      expect(text).to eq 'Hello \\(world\\) \\#tag \\@you \\*bold\\* '.rstrip
    end

    it 'keeps URLs as-is (no billing surcharge on LinkedIn)' do
      text = described_class.post_text(status_with('Lire https://example.com/article'))

      expect(text).to include 'https://example.com/article'
    end

    it 'passes a 3000-char post through whole (Epsilon long posts fit)' do
      long_text = 'a' * 2_900

      expect(described_class.post_text(status_with(long_text))).to eq long_text
    end

    it 'truncates beyond 3000 with the language-matched suffix, within the limit' do
      text = described_class.post_text(status_with('mot ' * 1_000, language: 'fr'))

      expect(text).to end_with '… \\(suite sur Epsilon social\\)'
      expect(text.length).to be <= described_class::CHAR_LIMIT
    end

    it 'never cuts in the middle of an escape sequence' do
      text = described_class.post_text(status_with("#{'a' * 2_960}(((((((((((((((((((("))

      expect(text).to_not match(/[^\\]\\\z/)
      expect(text.length).to be <= described_class::CHAR_LIMIT
    end

    it 'renders polls as hard text with the vote CTA' do
      poll = instance_double(Poll, options: %w(Oui Non))

      text = described_class.post_text(status_with('Alors ?', poll: poll))

      expect(text).to include 'Sondage — votez sur Epsilon social :'
      expect(text).to include '· Oui'
    end
  end
end
