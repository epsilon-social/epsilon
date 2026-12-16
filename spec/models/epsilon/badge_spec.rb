# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::Badge do
  describe 'validations' do
    it 'accepts the fabricated defaults' do
      expect(Fabricate.build('Epsilon::Badge')).to be_valid
    end

    it 'rejects malformed slugs, colors and unknown icons', :aggregate_failures do
      expect(Fabricate.build('Epsilon::Badge', slug: 'Not A Slug')).to_not be_valid
      expect(Fabricate.build('Epsilon::Badge', color: 'red')).to_not be_valid
      expect(Fabricate.build('Epsilon::Badge', icon: 'not-an-icon')).to_not be_valid
    end

    it 'rejects duplicate slugs' do
      Fabricate('Epsilon::Badge', slug: 'founder')

      expect(Fabricate.build('Epsilon::Badge', slug: 'founder')).to_not be_valid
    end
  end

  describe '#display_name' do
    it 'localizes with English then canonical-name fallbacks', :aggregate_failures do
      badge = Fabricate.build('Epsilon::Badge', name: 'Canonical', name_translations: { 'en' => 'Ambassador', 'fr' => 'Ambassadeur' })

      expect(badge.display_name(:fr)).to eq 'Ambassadeur'
      expect(badge.display_name(:de)).to eq 'Ambassador'

      badge.name_translations = {}
      expect(badge.display_name(:fr)).to eq 'Canonical'
    end
  end

  describe 'display scopes' do
    it 'orders active badges by position then seniority', :aggregate_failures do
      late     = Fabricate('Epsilon::Badge', position: 2)
      early    = Fabricate('Epsilon::Badge', position: 1)
      inactive = Fabricate('Epsilon::Badge', position: 0, is_active: false)

      expect(described_class.active).to_not include(inactive)
      expect(described_class.active.in_display_order).to eq [early, late]
    end
  end
end
