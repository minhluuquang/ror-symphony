Rails.application.routes.draw do
  root "dashboard#index"
  post "dashboard/refresh" => "dashboard#refresh", as: :dashboard_refresh

  get "health" => "health#show"
  get "up" => "rails/health#show", as: :rails_health_check

  namespace :api do
    namespace :v1 do
      resource :state, only: :show, controller: :state
      resources :issues, only: :show, param: :identifier
      resource :refresh, only: :create, controller: :refresh
    end
  end
end
