# frozen_string_literal: true

module Admin
  module Epsilon
    class CategoriesController < Admin::BaseController
      CATEGORIES_PER_PAGE = 25
      HASHTAGS_PER_PAGE = 50
      ACCOUNTS_PER_PAGE = 50
      PREVIEW_LIMIT = 20
      # Far above any legitimate import (400 accounts ~ 10 KB); keeps a hostile
      # or accidental upload from being slurped into memory.
      MAX_CSV_SIZE = 1.megabyte
      # Flash messages live in the session cookie (~4 KB): list only the first
      # few unresolved identifiers.
      NOT_FOUND_LIST_LIMIT = 10
      HEADER_IDENTIFIER_CELLS = %w(username account acct compte utilisateur).freeze
      HEADER_CATEGORY_CELLS = %w(category categorie catégorie).freeze

      def index
        authorize :tag, :index?

        @categories = ::Epsilon::Categorization::CategoryMaster
          .order(:name)
          .page(params[:page])
          .per(CATEGORIES_PER_PAGE)

        category_ids = @categories.map(&:id)
        @hashtag_counts = ::Epsilon::Categorization::HashtagMapping.where(category_master_id: category_ids).group(:category_master_id).count
        @preview_mappings = ::Epsilon::Categorization::HashtagMapping.preview_per_category(category_ids, PREVIEW_LIMIT).group_by(&:category_master_id)
        @preview_tags = resolve_tags(@preview_mappings.values.flatten.map(&:hashtag))

        @search_hashtag = normalized_search_hashtag

        if @search_hashtag.present?
          @search_tags = Tag.containing_name(@search_hashtag).order(:name).page(params[:page]).per(HASHTAGS_PER_PAGE)
          @category_ids_by_hashtag = ::Epsilon::Categorization::HashtagMapping
            .where(hashtag: @search_tags.map(&:name))
            .pluck(:hashtag, :category_master_id)
            .group_by(&:first)
            .transform_values { |pairs| pairs.map(&:last) }
          @all_categories = ::Epsilon::Categorization::CategoryMaster.active.order(:name).to_a
        end
      end

      def show
        authorize :tag, :show?

        @category = ::Epsilon::Categorization::CategoryMaster.find(params[:id])
        @hashtags = @category.hashtag_mappings.order(:hashtag).page(params[:page]).per(HASHTAGS_PER_PAGE)
        @tags = resolve_tags(@hashtags.map(&:hashtag))
        @other_categories = ::Epsilon::Categorization::CategoryMaster.active.where.not(id: @category.id).order(:name)
        @account_assignments = @category.account_category_assignments
          .includes(:account)
          .order(created_at: :desc)
          .page(params[:accounts_page])
          .per(ACCOUNTS_PER_PAGE)
      end

      def create
        authorize :tag, :update?

        translations = translation_params
        name = primary_name(translations)
        @category = ::Epsilon::Categorization::CategoryMaster.new(name: name, name_translations: translations, slug: unique_category_slug(name))

        if @category.save
          redirect_to admin_epsilon_categories_path, notice: t('admin.epsilon.categorization.category_created', name: @category.display_name)
        else
          redirect_to admin_epsilon_categories_path, alert: @category.errors.full_messages.to_sentence
        end
      end

      def update
        authorize :tag, :update?

        @category = ::Epsilon::Categorization::CategoryMaster.find(params[:id])
        translations = translation_params

        if @category.update(name: primary_name(translations), name_translations: translations)
          redirect_to admin_epsilon_category_path(@category), notice: t('admin.epsilon.categorization.category_updated')
        else
          redirect_to admin_epsilon_category_path(@category), alert: @category.errors.full_messages.to_sentence
        end
      end

      def destroy
        authorize :tag, :update?

        @category = ::Epsilon::Categorization::CategoryMaster.find(params[:id])
        @category.destroy!

        redirect_to admin_epsilon_categories_path, notice: t('admin.epsilon.categorization.category_deleted', name: @category.display_name)
      end

      def reassign_hashtags
        authorize :tag, :update?

        @category = ::Epsilon::Categorization::CategoryMaster.find(params[:id])
        hashtags = Array(params[:hashtags]).map { |hashtag| hashtag.to_s.strip }.compact_blank

        if params[:mode] == 'remove'
          count = remove_hashtag_mappings(@category, hashtags)
          notice = t('admin.epsilon.categorization.hashtags_removed', count: count)
        else
          target = ::Epsilon::Categorization::CategoryMaster.active.find(params[:target_category_id])

          if params[:mode] == 'copy'
            count = add_hashtag_mappings(target, hashtags)
            notice = t('admin.epsilon.categorization.hashtags_copied', count: count, category: target.display_name)
          else
            count = migrate_hashtag_mappings(@category, target, hashtags)
            notice = t('admin.epsilon.categorization.hashtags_migrated', count: count, category: target.display_name)
          end
        end

        redirect_to admin_epsilon_category_path(@category), notice: notice
      rescue ActiveRecord::RecordNotFound
        redirect_to admin_epsilon_category_path(@category), alert: t('admin.epsilon.categorization.migrate_target_missing')
      end

      def add_hashtags
        authorize :tag, :update?

        @category = ::Epsilon::Categorization::CategoryMaster.find(params[:id])
        hashtags = parse_hashtags(params[:new_hashtags])
        added = add_hashtag_mappings(@category, hashtags)

        redirect_to admin_epsilon_category_path(@category), notice: t('admin.epsilon.categorization.hashtags_added', count: added)
      end

      def assign_account
        authorize :tag, :update?

        @category = ::Epsilon::Categorization::CategoryMaster.find(params[:id])
        account = resolve_known_account(params[:acct]) || fetch_remote_account(params[:acct])

        if account.nil?
          redirect_to admin_epsilon_category_path(@category), alert: t('admin.epsilon.categorization.account_not_found', acct: params[:acct].to_s.strip)
        elsif @category.account_category_assignments.find_or_create_by!(account: account).previously_new_record?
          redirect_to admin_epsilon_category_path(@category), notice: t('admin.epsilon.categorization.account_assigned', acct: account.pretty_acct)
        else
          redirect_to admin_epsilon_category_path(@category), notice: t('admin.epsilon.categorization.account_already_assigned', acct: account.pretty_acct)
        end
      end

      def remove_account
        authorize :tag, :update?

        @category = ::Epsilon::Categorization::CategoryMaster.find(params[:id])
        @category.account_category_assignments.where(account_id: params[:account_id]).destroy_all

        redirect_to admin_epsilon_category_path(@category), notice: t('admin.epsilon.categorization.account_removed')
      end

      # Per-category import: one account identifier per line (first column when
      # the file has several).
      def import_accounts_csv
        authorize :tag, :update?

        @category = ::Epsilon::Categorization::CategoryMaster.find(params[:id])

        if (error = csv_file_error(params[:file]))
          redirect_to admin_epsilon_category_path(@category), alert: error
          return
        end

        result = new_import_result

        csv_rows(params[:file]).each do |row|
          identifier = row.first.to_s.strip
          next if identifier.blank?

          assign_identifier(@category, identifier, result)
        end

        redirect_to admin_epsilon_category_path(@category), notice: csv_summary(result)
      end

      # Global import: `identifier,category` rows, where the category cell
      # matches a slug or an EN/FR name (case-insensitive).
      def import_assignments_csv
        authorize :tag, :update?

        if (error = csv_file_error(params[:file]))
          redirect_to admin_epsilon_categories_path, alert: error
          return
        end

        lookup = category_lookup
        result = new_import_result

        csv_rows(params[:file]).each do |row|
          identifier = row.first.to_s.strip
          category_name = row.second.to_s.strip
          next if identifier.blank? && category_name.blank?

          category = lookup[category_name.downcase]

          if category.nil?
            result[:category_not_found] += 1
          else
            assign_identifier(category, identifier, result)
          end
        end

        redirect_to admin_epsilon_categories_path, notice: csv_summary(result)
      end

      private

      def parse_hashtags(raw)
        raw.to_s.split(/[\s,]+/).map { |hashtag| HashtagNormalizer.new.normalize(hashtag) }.compact_blank.uniq
      end

      def migrate_hashtag_mappings(source, target, hashtags)
        return 0 if hashtags.empty? || target.id == source.id

        moved = 0

        ::Epsilon::Categorization::HashtagMapping.where(category_master_id: source.id, hashtag: hashtags).find_each do |mapping|
          if ::Epsilon::Categorization::HashtagMapping.exists?(category_master_id: target.id, hashtag: mapping.hashtag)
            mapping.destroy!
          else
            mapping.update!(category_master_id: target.id)
          end

          moved += 1
        end

        moved
      end

      def add_hashtag_mappings(category, hashtags)
        return 0 if hashtags.empty?

        added = 0

        hashtags.each do |hashtag|
          mapping = ::Epsilon::Categorization::HashtagMapping.where(category_master_id: category.id, hashtag: hashtag).first_or_create!
          added += 1 if mapping.previously_new_record?
        end

        added
      end

      def remove_hashtag_mappings(category, hashtags)
        return 0 if hashtags.empty?

        ::Epsilon::Categorization::HashtagMapping.where(category_master_id: category.id, hashtag: hashtags).delete_all
      end

      def translation_params
        permitted = params.require(:category).permit(name_translations: ::Epsilon::Categorization::CategoryMaster::TRANSLATED_LOCALES)
        (permitted[:name_translations] || {}).to_h.transform_values { |value| value.to_s.strip }.compact_blank
      end

      def primary_name(translations)
        translations['en'].presence || translations.values.find(&:present?).to_s
      end

      def unique_category_slug(source)
        base = source.parameterize.presence&.first(50) || 'category'
        slug = base
        suffix = 2

        while ::Epsilon::Categorization::CategoryMaster.exists?(slug: slug)
          tail = "-#{suffix}"
          slug = "#{base.first(50 - tail.length)}#{tail}"
          suffix += 1
        end

        slug
      end

      # Resolves `username` or `username@domain` (leading @ tolerated) to a
      # local or already-known federated account. No network here: the webfinger
      # fallbacks below decide per flow how to fetch unknown remote accounts.
      def resolve_known_account(identifier)
        value = identifier.to_s.strip.delete_prefix('@')
        return if value.blank?

        username, domain = value.split('@', 2)
        # A full handle on our own domain is a local account: locals are stored
        # with a nil domain, so find_remote would never match (and the CSV flow
        # would enqueue a webfinger fetch that can never assign it).
        domain = nil if domain.present? && TagManager.instance.local_domain?(domain)
        domain.present? ? Account.find_remote(username, domain) : Account.find_local(username)
      end

      # Single-account form only: one synchronous webfinger fetch lets admins
      # paste any fediverse handle. CSV imports must stay off the network (400
      # sequential fetches would time the request out) and enqueue instead.
      def fetch_remote_account(identifier)
        value = identifier.to_s.strip.delete_prefix('@')
        return unless value.include?('@')

        ResolveAccountService.new.call(value)
      rescue => e
        Rails.logger.warn("[Epsilon] Account fetch failed for #{value}: #{e.class}")
        nil
      end

      def assign_identifier(category, identifier, result)
        value = identifier.strip.delete_prefix('@')
        account = resolve_known_account(value)

        if account
          if category.account_category_assignments.find_or_create_by!(account: account).previously_new_record?
            result[:assigned] += 1
          else
            result[:skipped] += 1
          end
        elsif value.include?('@')
          # Unknown federated account: fetch it in the background; re-running
          # the same import once resolved assigns it (idempotent).
          ResolveAccountWorker.perform_async(value)
          result[:resolving] += 1
        else
          result[:account_not_found] += 1
          result[:not_found_list] << identifier
        end
      end

      def csv_file_error(file)
        return t('admin.epsilon.categorization.csv_missing_file') if file.blank?

        t('admin.epsilon.categorization.csv_too_large') if file.size > MAX_CSV_SIZE
      end

      # Accepts a plain list or a CSV; blank rows and an optional header row
      # are ignored. Invalid UTF-8 bytes are scrubbed out so a binary upload
      # degrades into not-found rows instead of a database encoding error.
      def csv_rows(file)
        content = file.read.force_encoding(Encoding::UTF_8).scrub('')
        rows = CSV.parse(content).reject { |row| row.all? { |cell| cell.to_s.strip.blank? } }
        rows.shift if header_row?(rows.first)
        rows
      rescue CSV::MalformedCSVError
        []
      end

      def header_row?(row)
        return false if row.nil?

        first = row.first.to_s.strip.delete_prefix('@').downcase
        second = row.second.to_s.strip.downcase

        HEADER_IDENTIFIER_CELLS.include?(first) || HEADER_CATEGORY_CELLS.include?(second)
      end

      # Matches a CSV category cell against slugs and EN/FR names, all
      # case-insensitively.
      def category_lookup
        ::Epsilon::Categorization::CategoryMaster.active.each_with_object({}) do |category, lookup|
          keys = [category.slug, category.name, *category.name_translations.to_h.values]
          keys.each { |key| lookup[key.to_s.strip.downcase] = category if key.present? }
        end
      end

      def new_import_result
        result = Hash.new(0)
        result[:not_found_list] = []
        result
      end

      def csv_summary(result)
        parts = [
          t(
            'admin.epsilon.categorization.csv_summary',
            assigned: result[:assigned],
            skipped: result[:skipped],
            account_not_found: result[:account_not_found],
            category_not_found: result[:category_not_found]
          ),
        ]

        parts << t('admin.epsilon.categorization.csv_resolving', count: result[:resolving]) if result[:resolving].positive?
        parts << t('admin.epsilon.categorization.csv_not_found_list', list: not_found_preview(result[:not_found_list])) if result[:not_found_list].any?

        parts.join(' ')
      end

      def not_found_preview(identifiers)
        shown = identifiers.first(NOT_FOUND_LIST_LIMIT)
        rest = identifiers.size - shown.size
        rest.positive? ? "#{shown.join(', ')} (+#{rest})" : shown.join(', ')
      end

      def resolve_tags(hashtags)
        return {} if hashtags.blank?

        Tag.matching_name(hashtags).index_by { |tag| tag.name.downcase }
      end

      def normalized_search_hashtag
        params[:search_hashtag].to_s.strip.delete_prefix('#').downcase
      end
    end
  end
end
