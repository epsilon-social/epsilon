# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Epsilon : localized date-of-birth placeholders on sign-up' do
  before { Setting.min_age = 16 }

  def placeholders
    response.parsed_body.css('input[id^="user_date_of_birth_"]').map { |input| input['placeholder'] }
  end

  it 'uses the localized placeholders in French', :aggregate_failures do
    get '/auth/sign_up', params: { lang: 'fr' }

    expect(response).to have_http_status(200)
    expect(placeholders).to contain_exactly('JJ', 'MM', 'AAAA')
  end

  it 'uses the localized placeholders in English', :aggregate_failures do
    get '/auth/sign_up', params: { lang: 'en' }

    expect(response).to have_http_status(200)
    expect(placeholders).to contain_exactly('DD', 'MM', 'YYYY')
  end

  it "falls back to core's hardcoded placeholders for a locale without overrides", :aggregate_failures do
    get '/auth/sign_up', params: { lang: 'de' }

    expect(response).to have_http_status(200)
    expect(placeholders).to contain_exactly('DD', 'MM', 'YYYY')
  end
end
