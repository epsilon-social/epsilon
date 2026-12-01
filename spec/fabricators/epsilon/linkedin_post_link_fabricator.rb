# frozen_string_literal: true

Fabricator('Epsilon::LinkedinPostLink') do
  connection { Fabricate('Epsilon::LinkedinConnection') }
  direction :sent
  status
  linkedin_post_urn { sequence(:epsilon_linkedin_post_urn) { |i| "urn:li:share:#{7_000_000 + i}" } }
end
