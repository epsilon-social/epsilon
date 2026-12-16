# frozen_string_literal: true

require 'rails_helper'

# Google Play verification bots read the raw HTML of the declared legal URLs
# without executing JavaScript: the documents must be present in a <noscript>
# block, not only behind the SPA.
RSpec.describe 'Epsilon : crawlable legal pages' do
  describe 'GET /terms-of-service' do
    before { Fabricate(:terms_of_service, text: 'Crawlable terms body') }

    it 'embeds the current terms in the raw HTML', :aggregate_failures do
      get '/terms-of-service'

      expect(response).to have_http_status(200)
      expect(response.body).to include('Crawlable terms body')
      expect(response.parsed_body.at('noscript .terms-of-service-static')).to be_present
    end

    it 'serves a specific published version by date' do
      other = Fabricate(:terms_of_service, text: 'Other terms body', effective_date: 10.years.from_now.to_date)

      get "/terms-of-service/#{other.effective_date.iso8601}"

      expect(response.body).to include('Other terms body')
    end
  end

  describe 'GET /privacy-policy' do
    it 'embeds the privacy policy in the raw HTML', :aggregate_failures do
      get '/privacy-policy'

      expect(response).to have_http_status(200)
      expect(response.parsed_body.at('noscript .privacy-policy-static')).to be_present
    end
  end
end
