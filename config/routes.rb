Rails.application.routes.draw do
  root "sessions#index"

  resources :projects, only: %i[index create destroy]
  resources :sessions, only: %i[index new create show destroy]

  # Liveness probe (returns 200 if the app boots cleanly).
  get "up" => "rails/health#show", as: :rails_health_check
end
