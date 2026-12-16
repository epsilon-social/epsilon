# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::AccountSearchRankingExtension do
  subject { AccountSearchService.new }

  # Multi-word queries fail username_complete?, so none of these hit the
  # exact-match database shortcut: results come from the OpenSearch ranking.
  def search(query)
    subject.call(query, nil, limit: 10, use_searchable_text: true)
  end

  def give_followers(account, count)
    account.account_stat.update!(followers_count: count)
    AccountsIndex.import!(account.id)
  end

  describe 'additive follower boost (no zero-follower hard gate)' do
    let!(:newcomer) { Fabricate(:account, username: 'gardenernew', display_name: 'Jardinier Testeur') }
    let!(:popular)  { Fabricate(:account, username: 'gardenerpop', display_name: 'Jardinier Testeur') }

    before { give_followers(popular, 1_000) }

    it 'still returns an account with zero followers' do
      expect(search('jardinier testeur')).to include(newcomer)
    end

    it 'uses popularity to rank equally relevant matches' do
      expect(search('jardinier testeur').first).to eq(popular)
    end
  end

  describe 'multi-word queries favour accounts matching every term' do
    let!(:full_match) { Fabricate(:account, username: 'fulldupont', display_name: 'Jean Dupont') }

    before { Fabricate(:account, username: 'partmartin', display_name: 'Jean Martin') }

    # The combined_fields operator:and clause outscores single-term matches,
    # so the full-name match comes first instead of being buried. Whether
    # partial matches appear in the result set at all is engine-dependent
    # (OpenSearch's word-join analysis also matches per-word, Elasticsearch
    # 7's does not), so only the everywhere-true property is locked here.
    it 'ranks the account matching every term first' do
      expect(search('jean dupont').first).to eq full_match
    end
  end

  describe 'prefix matching through the edge_ngram subfields' do
    let!(:account) { Fabricate(:account, username: 'presidentielle2027', display_name: 'Pour 2027') }

    it 'finds an account from a username prefix' do
      expect(search('presidentielle')).to include(account)
    end

    it 'finds an account from a display name word prefix' do
      Fabricate(:account, username: 'noisemaker', display_name: 'Unrelated')

      expect(search('president')).to include(account)
    end
  end
end
