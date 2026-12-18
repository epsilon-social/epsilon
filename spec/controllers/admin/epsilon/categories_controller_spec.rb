# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Admin::Epsilon::CategoriesController do
  render_views

  let(:role) { Fabricate(:user_role, permissions: UserRole::FLAGS[:manage_taxonomies]) }
  let(:user) { Fabricate(:user, role: role) }

  before { sign_in user, scope: :user }

  describe 'GET #index' do
    it 'returns http success' do
      Fabricate(:epsilon_category_master)

      get :index

      expect(response).to have_http_status(:success)
    end
  end

  describe 'GET #index with a hashtag search' do
    it 'lists hashtags matching the term as a substring' do
      Fabricate(:tag, name: 'sport')
      Fabricate(:tag, name: 'frsports')
      Fabricate(:tag, name: 'music')

      get :index, params: { search_hashtag: 'sport' }

      expect(response).to have_http_status(:success)
      expect(response.body).to include('frsports')
      expect(response.body).to_not include('#music')
    end
  end

  describe 'GET #show' do
    it 'returns http success' do
      category = Fabricate(:epsilon_category_master)

      get :show, params: { id: category.id }

      expect(response).to have_http_status(:success)
    end
  end

  describe 'POST #create' do
    it 'creates a category with its translations and a generated slug' do
      expect do
        post :create, params: { category: { name_translations: { en: 'Cinema', fr: 'Cinéma' } } }
      end.to change(Epsilon::Categorization::CategoryMaster, :count).by(1)

      category = Epsilon::Categorization::CategoryMaster.last
      expect(category.name).to eq('Cinema')
      expect(category.name_translations).to eq('en' => 'Cinema', 'fr' => 'Cinéma')
      expect(category.slug).to be_present
      expect(response).to redirect_to(admin_epsilon_categories_path)
    end
  end

  describe 'PATCH #update' do
    it 'renames the category' do
      category = Fabricate(:epsilon_category_master)

      patch :update, params: { id: category.id, category: { name_translations: { en: 'Movies', fr: 'Films' } } }

      category.reload
      expect(category.name).to eq('Movies')
      expect(category.name_translations).to eq('en' => 'Movies', 'fr' => 'Films')
      expect(response).to redirect_to(admin_epsilon_category_path(category))
    end
  end

  describe 'DELETE #destroy' do
    it 'deletes the category' do
      category = Fabricate(:epsilon_category_master)

      expect { delete :destroy, params: { id: category.id } }
        .to change(Epsilon::Categorization::CategoryMaster, :count).by(-1)

      expect(response).to redirect_to(admin_epsilon_categories_path)
    end
  end

  describe 'POST #reassign_hashtags' do
    let(:source) { Fabricate(:epsilon_category_master) }
    let(:target) { Fabricate(:epsilon_category_master) }

    before { Fabricate(:epsilon_hashtag_mapping, category_master: source, hashtag: 'chien') }

    it 'migrates hashtags to the target and removes them from the source' do
      post :reassign_hashtags, params: { id: source.id, target_category_id: target.id, hashtags: ['chien'], mode: 'migrate' }

      expect(source.hashtag_mappings.where(hashtag: 'chien')).to be_empty
      expect(target.hashtag_mappings.where(hashtag: 'chien')).to be_present
    end

    it 'copies hashtags to the target while keeping them in the source' do
      post :reassign_hashtags, params: { id: source.id, target_category_id: target.id, hashtags: ['chien'], mode: 'copy' }

      expect(source.hashtag_mappings.where(hashtag: 'chien')).to be_present
      expect(target.hashtag_mappings.where(hashtag: 'chien')).to be_present
    end

    it 'removes hashtags from the source' do
      post :reassign_hashtags, params: { id: source.id, hashtags: ['chien'], mode: 'remove' }

      expect(source.hashtag_mappings.where(hashtag: 'chien')).to be_empty
    end
  end

  describe 'POST #add_hashtags' do
    it 'adds normalized hashtags to the category' do
      category = Fabricate(:epsilon_category_master)

      post :add_hashtags, params: { id: category.id, new_hashtags: '#Chien, Chats ÉLÉPHANT' }

      expect(category.hashtag_mappings.pluck(:hashtag)).to contain_exactly('chien', 'chats', 'elephant')
      expect(response).to redirect_to(admin_epsilon_category_path(category))
    end
  end

  describe 'POST #assign_account' do
    let(:category) { Fabricate(:epsilon_category_master) }

    it 'assigns a local account by username, tolerating a leading @' do
      account = Fabricate(:account, username: 'alice')

      post :assign_account, params: { id: category.id, acct: '@alice' }

      expect(category.assigned_accounts).to contain_exactly(account)
      expect(flash[:notice]).to be_present
    end

    it 'assigns an already-known federated account by username@domain' do
      account = Fabricate(:account, username: 'bob', domain: 'remote.example')

      post :assign_account, params: { id: category.id, acct: 'bob@remote.example' }

      expect(category.assigned_accounts).to contain_exactly(account)
    end

    it 'resolves a full handle on the local domain as a local account' do
      account = Fabricate(:account, username: 'dora')

      post :assign_account, params: { id: category.id, acct: "dora@#{Rails.configuration.x.local_domain}" }

      expect(category.assigned_accounts).to contain_exactly(account)
    end

    it 'does not duplicate an existing assignment' do
      account = Fabricate(:account, username: 'alice')
      Fabricate(:epsilon_account_category_assignment, account: account, category_master: category)

      expect { post :assign_account, params: { id: category.id, acct: 'alice' } }
        .to_not change(Epsilon::Categorization::AccountCategoryAssignment, :count)
    end

    it 'fetches an unknown federated account over webfinger and assigns it' do
      account = Fabricate(:account, username: 'carol', domain: 'other.example')
      service = instance_double(ResolveAccountService, call: account)
      allow(ResolveAccountService).to receive(:new).and_return(service)

      post :assign_account, params: { id: category.id, acct: 'carol@faraway.example' }

      expect(service).to have_received(:call).with('carol@faraway.example')
      expect(category.assigned_accounts).to contain_exactly(account)
    end

    it 'alerts when the account is unknown and cannot be fetched' do
      service = instance_double(ResolveAccountService, call: nil)
      allow(ResolveAccountService).to receive(:new).and_return(service)

      post :assign_account, params: { id: category.id, acct: 'nobody@nowhere.example' }

      expect(flash[:alert]).to be_present
      expect(category.assigned_accounts).to be_empty
    end
  end

  describe 'DELETE #remove_account' do
    it 'removes the assignment' do
      assignment = Fabricate(:epsilon_account_category_assignment)
      category = assignment.category_master

      expect { delete :remove_account, params: { id: category.id, account_id: assignment.account_id } }
        .to change(Epsilon::Categorization::AccountCategoryAssignment, :count).by(-1)

      expect(response).to redirect_to(admin_epsilon_category_path(category))
    end
  end

  describe 'POST #import_accounts_csv' do
    let(:category) { Fabricate(:epsilon_category_master) }

    def csv_file(content)
      Rack::Test::UploadedFile.new(StringIO.new(content), 'text/csv', original_filename: 'accounts.csv')
    end

    it 'assigns one account per line and lists unknown local usernames' do
      Fabricate(:account, username: 'alice')
      Fabricate(:account, username: 'bob', domain: 'remote.example')

      post :import_accounts_csv, params: { id: category.id, file: csv_file("@alice\nbob@remote.example\nghost\n") }

      expect(category.assigned_accounts.count).to eq(2)
      expect(flash[:notice]).to include('ghost')
    end

    it 'enqueues a background fetch for unknown federated accounts instead of failing them' do
      allow(ResolveAccountWorker).to receive(:perform_async)

      post :import_accounts_csv, params: { id: category.id, file: csv_file("stranger@faraway.example\n") }

      expect(ResolveAccountWorker).to have_received(:perform_async).with('stranger@faraway.example')
      expect(category.assigned_accounts).to be_empty
      expect(flash[:notice]).to be_present
    end

    it 'alerts when no file is given' do
      post :import_accounts_csv, params: { id: category.id }

      expect(flash[:alert]).to be_present
    end
  end

  describe 'POST #import_assignments_csv' do
    def csv_file(content)
      Rack::Test::UploadedFile.new(StringIO.new(content), 'text/csv', original_filename: 'assignments.csv')
    end

    it 'assigns accounts to categories matched by slug or localized name, skipping the header row' do
      sports = Fabricate(:epsilon_category_master, slug: 'sports', name: 'Sports', name_translations: { 'en' => 'Sports', 'fr' => 'Sport' })
      music = Fabricate(:epsilon_category_master, slug: 'music', name: 'Music', name_translations: { 'en' => 'Music', 'fr' => 'Musique' })
      alice = Fabricate(:account, username: 'alice')
      bob = Fabricate(:account, username: 'bob', domain: 'remote.example')

      csv = "username,category\nalice,SPORTS\nbob@remote.example,musique\nalice,Musique\nghost,sports\nalice,unknown-category\n"
      post :import_assignments_csv, params: { file: csv_file(csv) }

      expect(sports.assigned_accounts).to contain_exactly(alice)
      expect(music.assigned_accounts).to contain_exactly(alice, bob)
      expect(flash[:notice]).to include('3')
    end

    it 'counts already-assigned rows as skipped instead of failing' do
      category = Fabricate(:epsilon_category_master, slug: 'sports')
      account = Fabricate(:account, username: 'alice')
      Fabricate(:epsilon_account_category_assignment, account: account, category_master: category)

      expect { post :import_assignments_csv, params: { file: csv_file("alice,sports\n") } }
        .to_not change(Epsilon::Categorization::AccountCategoryAssignment, :count)

      expect(flash[:notice]).to be_present
    end

    it 'handles a malformed CSV gracefully' do
      post :import_assignments_csv, params: { file: csv_file("\"broken\nalice,sports") }

      expect(response).to redirect_to(admin_epsilon_categories_path)
    end

    it 'alerts when no file is given' do
      post :import_assignments_csv, params: {}

      expect(flash[:alert]).to be_present
    end
  end

  describe 'authorization' do
    let(:category) { Fabricate(:epsilon_category_master) }

    context 'when signed in without the manage_taxonomies permission' do
      let(:role) { Fabricate(:user_role, permissions: UserRole::Flags::NONE) }

      it 'forbids every account management action' do
        get :show, params: { id: category.id }
        expect(response).to have_http_status(403)

        post :assign_account, params: { id: category.id, acct: 'alice' }
        expect(response).to have_http_status(403)

        delete :remove_account, params: { id: category.id, account_id: 1 }
        expect(response).to have_http_status(403)

        post :import_accounts_csv, params: { id: category.id }
        expect(response).to have_http_status(403)

        post :import_assignments_csv, params: {}
        expect(response).to have_http_status(403)
      end

      it 'does not create an assignment' do
        Fabricate(:account, username: 'alice')

        expect { post :assign_account, params: { id: category.id, acct: 'alice' } }
          .to_not change(Epsilon::Categorization::AccountCategoryAssignment, :count)
      end
    end
  end

  describe 'hostile CSV input' do
    let(:category) { Fabricate(:epsilon_category_master) }

    def csv_file(content)
      Rack::Test::UploadedFile.new(StringIO.new(content), 'text/csv', original_filename: 'accounts.csv')
    end

    it 'treats an SQL payload as a plain unknown username' do
      post :import_accounts_csv, params: { id: category.id, file: csv_file("x'; DROP TABLE accounts;--\n") }

      expect(response).to redirect_to(admin_epsilon_category_path(category))
      expect(Account.count).to be >= 0
      expect(category.assigned_accounts).to be_empty
    end

    it 'degrades a binary file into not-found rows instead of a database error' do
      binary = (+"ali\xFFce\n\xFE\xFF").force_encoding(Encoding::ASCII_8BIT)

      post :import_accounts_csv, params: { id: category.id, file: csv_file(binary) }

      expect(response).to redirect_to(admin_epsilon_category_path(category))
      expect(category.assigned_accounts).to be_empty
    end

    it 'rejects an oversized file without reading it' do
      post :import_accounts_csv, params: { id: category.id, file: csv_file('a' * (described_class::MAX_CSV_SIZE + 1)) }

      expect(flash[:alert]).to be_present
      expect(category.assigned_accounts).to be_empty
    end
  end
end
