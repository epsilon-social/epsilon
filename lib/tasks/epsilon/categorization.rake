# frozen_string_literal: true

namespace :epsilon do
  namespace :categorization do
    desc 'Enqueue categorization for local statuses never categorized (arg: window in days, default 30) — rake epsilon:categorization:backfill_local[30]'
    task :backfill_local, [:days] => :environment do |_t, args|
      days = (args[:days] || 30).to_i

      scope = Status.local
        .where(reblog_of_id: nil)
        .where(created_at: days.days.ago..)
        .where.not(id: Epsilon::Categorization::LocalPostCategorization.select(:status_id))

      total = 0

      scope.in_batches(of: 1_000) do |batch|
        ids = batch.ids
        Epsilon::Categorization::CategorizeStatusWorker.push_bulk(ids)
        total += ids.size
      end

      puts "Enqueued categorization for #{total} local status(es) from the last #{days} day(s)."
    end

    desc 'Backfill AUTHOR categorizations for accounts with assigned categories (arg: window in days, default 30) — rake epsilon:categorization:backfill_author_categories[30]'
    task :backfill_author_categories, [:days] => :environment do |_t, args|
      days = (args[:days] || 30).to_i
      total = 0

      # Direct inserts, on purpose: re-enqueueing CategorizeStatusWorker would
      # inject old posts into subscribers' home feeds. Idempotent (unique index
      # on status/category) and batched, safe to re-run.
      Epsilon::Categorization::AccountCategoryAssignment.find_each do |assignment|
        scope = Status
          .where(account_id: assignment.account_id, reblog_of_id: nil)
          .where(created_at: days.days.ago..)

        scope.in_batches(of: 1_000) do |batch|
          now = Time.now.utc
          rows = batch.ids.map do |status_id|
            {
              status_id: status_id,
              category_master_id: assignment.category_master_id,
              source: 'AUTHOR',
              confidence_score: 100,
              is_validated: true,
              created_at: now,
              updated_at: now,
            }
          end

          next if rows.empty?

          result = Epsilon::Categorization::LocalPostCategorization.insert_all(rows, unique_by: :idx_unique_post_categories)
          total += result.rows.size
        end
      end

      puts "Backfilled #{total} AUTHOR categorization(s) from the last #{days} day(s)."
    end
  end
end
