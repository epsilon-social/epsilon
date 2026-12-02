# frozen_string_literal: true

namespace :epsilon do
  namespace :bridges do
    desc 'Lift a burst freeze early (USERNAME=alice)'
    task unfreeze: :environment do
      account = Account.find_local(ENV.fetch('USERNAME'))
      abort 'No such local account.' if account.nil?

      Epsilon::Bridge::Burst.new.unfreeze!(account.id)
      puts "Bridges of @#{account.username} unfrozen."
    end
  end
end
