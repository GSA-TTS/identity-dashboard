Rails.application.routes.draw do
  devise_for :users, skip: [:sessions]

  devise_scope :user do
    get '/users/logout' => 'users/sessions#destroy', as: :destroy_user_session
  end
  get '/auth/logindotgov/callback' => 'users/omniauth#callback'
  get '/auth/failure' => 'users/omniauth#failure'
  get 'users/none' => 'users#none'
  delete '/delete_unconfirmed_users' => 'unconfirmed_users#destroy'
  get '/env' => 'env#index'
  get '/internal_reports/user_permissions' => 'internal_reports#user_permissions'

  resources :users, except: %i[edit]
  resources :banners, except: :destroy
  resources :service_config_wizard, except: %i[index edit]
  resources :auth_tokens, only: %i[index new create]

  get '/teams/all' => 'teams#all'
  resources :teams

  scope module: 'teams' do
    resources :teams do
      get '/users/:id/remove_confirm', to: 'users#remove_confirm', as: :remove_confirm
      resources :users

      resources :hosted_form_keys, path: 'form_keys', only: %i[index edit update], param: :role do
        post :push, on: :collection
      end
      resources :hosted_forms, path: 'forms' do
        member do
          post :publish
          get :retire_confirm
          post :retire
        end
        resources :questions, controller: 'hosted_form_questions', except: %i[index show] do
          post :move, on: :member
        end
        resources :versions, controller: 'hosted_form_versions', only: :show, param: :number
        resources :submissions, controller: 'hosted_form_submissions', only: %i[index show] do
          put :acknowledgement, on: :member, to: 'hosted_form_submissions#acknowledge'
          resources :messages, controller: 'hosted_form_messages', only: %i[index update]
        end
      end
    end
  end

  get '/tools/saml_request' => 'tools#saml_request'
  post '/tools/saml_request' => 'tools#validate_saml_request'
  get '/extracts' => 'extracts#index'
  post '/extracts' => 'extracts#create'

  get '/service_providers/all' => 'service_providers#all'
  get '/service_providers/deleted' => 'service_providers#deleted'
  post '/service_providers/publish' => 'service_providers#publish'
  resources :service_providers
  resources :promotion_requests, only: :create

  get '/security_events/all' => 'security_events#all'
  post '/security_events/search' => 'security_events#search'
  resources :security_events, only: %i[index show]

  get '/reports(/:team/:uuid/:date)' => 'analytics#index', as: :analytics
  post '/reports' => 'analytics#fetch'

  get '/reports/download' => 'analytics#download', as: :analytics_download

  post '/api/security_events' => 'api/security_events#create'
  get '/api/service_providers' => 'api/service_providers#index'
  get '/api/service_providers/:id' => 'api/service_providers#show'

  get '/system-use' => 'home#system_use'
  root to: 'home#index'

  # preserve old Groups route
  get '/groups/:id', to: redirect('/teams/%{id}')

  # salesforce
  get '/salesforce' => 'salesforce#index'

  get '/documentation' => 'docs_redirect#show'
end
