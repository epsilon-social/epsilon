# frozen_string_literal: true

Fabricator('Epsilon::LinkedinConnection') do
  account
  linkedin_member_id { sequence(:epsilon_linkedin_member_id) { |i| "li-member-#{i}" } }
  linkedin_name 'Jean Testeur'
  send_enabled true
  status :active
end
