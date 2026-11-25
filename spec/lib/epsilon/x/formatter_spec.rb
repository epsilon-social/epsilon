# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::X::Formatter do
  def status_with(text, language: 'fr', locale: nil, poll: nil)
    user    = locale ? instance_double(User, locale: locale) : nil
    account = instance_double(Account, user: user)

    instance_double(Status, text: text, language: language, account: account, preloadable_poll: poll)
  end

  describe '.tweet_text' do
    it 'passes short text through unchanged' do
      expect(described_class.tweet_text(status_with('Bonjour Epsilon !'))).to eq 'Bonjour Epsilon !'
    end

    it 'keeps URLs intact (links are forwarded, billed 0.20 $)' do
      text = described_class.tweet_text(status_with('Regardez https://example.com/article c'))

      expect(text).to include 'https://example.com/article'
    end

    it 'keeps hashtags and mentions as plain text' do
      expect(described_class.tweet_text(status_with('Hello #epsilon et @alice'))).to eq 'Hello #epsilon et @alice'
    end

    it 'truncates long French posts with the French suffix, under the weighted limit' do
      text = described_class.tweet_text(status_with('mot ' * 200, language: 'fr'))

      expect(text).to end_with '… (suite sur Epsilon social)'
      expect(described_class.weighted_length(text)).to be <= described_class::TWEET_WEIGHT_LIMIT
    end

    it 'uses the English suffix for English posts' do
      text = described_class.tweet_text(status_with('word ' * 200, language: 'en'))

      expect(text).to end_with '… (more on Epsilon social)'
    end

    it 'uses the English suffix for any non-French language' do
      text = described_class.tweet_text(status_with('wort ' * 200, language: 'de'))

      expect(text).to end_with '… (more on Epsilon social)'
    end

    it 'falls back to the author locale when the post has no language' do
      text = described_class.tweet_text(status_with('word ' * 200, language: nil, locale: 'en'))

      expect(text).to end_with '… (more on Epsilon social)'
    end

    it 'defaults to French when neither language nor locale is known' do
      text = described_class.tweet_text(status_with('mot ' * 200, language: nil))

      expect(text).to end_with '… (suite sur Epsilon social)'
    end

    it 'never splits a URL when truncating: the URL fits whole or is dropped' do
      text = described_class.tweet_text(status_with("#{'mot ' * 70}https://example.com/un/chemin/assez/long #{'fin ' * 30}"))

      expect(text).to(satisfy { |t| t.include?('https://example.com/un/chemin/assez/long') || t.exclude?('https://') })
      expect(text).to_not match(%r{https?://\S*\z})
    end

    it 'counts emoji with weight 2 so emoji-heavy posts still fit' do
      text = described_class.tweet_text(status_with('🎉' * 300))

      expect(described_class.weighted_length(text)).to be <= described_class::TWEET_WEIGHT_LIMIT
    end

    it 'renders polls as hard text with a French vote CTA' do
      poll = instance_double(Poll, options: ['Café', 'Thé'])

      text = described_class.tweet_text(status_with('Votre boisson ?', poll: poll))

      expect(text).to eq "Votre boisson ?\n\nSondage — votez sur Epsilon social :\n· Café\n· Thé"
    end

    it 'renders polls with an English CTA for English posts' do
      poll = instance_double(Poll, options: %w(Coffee Tea))

      text = described_class.tweet_text(status_with('Your drink?', language: 'en', poll: poll))

      expect(text).to include 'Poll — vote on Epsilon social:'
    end

    it 'omits the poll block when the caller sends a real X poll' do
      poll = instance_double(Poll, options: %w(Oui Non))

      text = described_class.tweet_text(status_with('Alors ?', poll: poll), include_poll: false)

      expect(text).to eq 'Alors ?'
    end

    it 'never truncates for premium-linked accounts (25k limit > Epsilon 9k max)' do
      long_post = 'mot ' * 2000

      text = described_class.tweet_text(status_with(long_post), premium: true)

      expect(text).to eq long_post.strip
      expect(text).to_not include '(suite sur Epsilon social)'
    end

    it 'cuts at a word boundary' do
      text = described_class.tweet_text(status_with("#{'alpha beta gamma delta ' * 30}fin"))
      body = text.delete_suffix('… (suite sur Epsilon social)')

      expect(%w(alpha beta gamma delta).any? { |word| body.rstrip.end_with?(word) }).to be true
    end
  end

  describe '.weighted_length' do
    it 'weights latin text 1 and emoji 2' do
      expect(described_class.weighted_length('abc')).to eq 3
      expect(described_class.weighted_length('ab🎉')).to eq 4
    end

    it 'weights any URL as a flat 23 regardless of its length' do
      expect(described_class.weighted_length('https://example.com/a/very/very/long/path/that/goes/on')).to eq 23
      expect(described_class.weighted_length('go https://a.io now')).to eq 23 + 7
    end
  end
end
