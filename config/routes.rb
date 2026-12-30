# The reader's pages, at the old addresses. The engine is mounted at the
# site's root ahead of Radiant's page routes (see the engine), so anything
# not matched here goes on to Radiant. The directory and account folders
# come from the reader.profiles_path and reader.preferences_path settings,
# read when the routes load, as before. Every named route answers any
# method, as Rails 2's did.
RadiantReader::Engine.routes.draw do
  readers_prefix = RadiantReader::Engine.path_setting("reader.profiles_path", "directory")
  accounts_prefix = RadiantReader::Engine.path_setting("reader.preferences_path", "account")

  scope readers_prefix do
    resources :readers, controller: "accounts"
    resources :messages, only: %i[index show] do
      get :preview, on: :member
    end
    resources :groups do
      resources :messages, only: %i[index show] do
        get :preview, on: :member
      end
    end
  end

  scope accounts_prefix do
    resource :reader_session
    resource :reader_activation, only: %i[show new]
    resource :password_reset
    resource :reader_sign_in_code, path: "sign_in_code", controller: "sign_in_codes", only: %i[new create show update]
  end

  match "#{accounts_prefix}/activate/:id/:activation_code", to: "reader_activations#update", as: :activate_me, via: :all
  match "#{accounts_prefix}/repassword/:id/:confirmation_code", to: "password_resets#edit", as: :repassword_me, via: :all
  # The registration form posts to its own address, so a form with mistakes
  # keeps it. Its old address in the directory goes to it.
  get "#{accounts_prefix}/register", to: "accounts#new", as: :registration
  post "#{accounts_prefix}/register", to: "accounts#create"
  match "#{accounts_prefix}/register", to: "accounts#new", as: :reader_register, via: :all
  match "#{accounts_prefix}/login", to: "reader_sessions#new", as: :reader_login, via: :all
  match "#{accounts_prefix}/logout", to: "reader_sessions#destroy", as: :reader_logout, via: :all
  match "#{accounts_prefix}/preferences", to: "accounts#edit", as: :reader_account, via: :all
  match "#{readers_prefix}/profile", to: "accounts#show", as: :reader_profile, via: :all
  match "#{accounts_prefix}/edit_profile", to: "accounts#edit_profile", as: :reader_edit_profile, via: :all
  match "#{accounts_prefix}/permission_denied", to: "accounts#permission_denied", as: :reader_permission_denied, via: :all

  match readers_prefix, to: "accounts#index", as: :reader_index, via: :all
  match accounts_prefix, to: "accounts#dashboard", as: :reader_dashboard, via: :all
end
