# frozen_string_literal: true

require 'rails_helper'

# iOS Universal Links and Android App Links break silently if these files
# redirect, change content type, or sit behind auth: both stores' verifiers
# fetch them anonymously and do not follow redirects.
RSpec.describe 'Epsilon : mobile deep-link well-known files' do
  describe 'GET /.well-known/apple-app-site-association' do
    it 'serves the AASA file directly as JSON', :aggregate_failures do
      get '/.well-known/apple-app-site-association'

      expect(response).to have_http_status(200)
      expect(response.content_type).to start_with('application/json')
      expect(response.parsed_body['applinks']).to be_present
    end
  end

  describe 'GET /.well-known/assetlinks.json' do
    it 'serves the Digital Asset Links file directly as JSON', :aggregate_failures do
      get '/.well-known/assetlinks.json'

      expect(response).to have_http_status(200)
      expect(response.content_type).to start_with('application/json')

      statement = response.parsed_body.first
      expect(statement['relation']).to be_present
      expect(statement.dig('target', 'package_name')).to be_present
    end
  end
end
