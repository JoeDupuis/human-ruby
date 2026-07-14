Rails.application.routes.draw do
  root "runs#new"

  resources :runs, param: :token, only: [:new, :create, :show] do
    resources :stdin_lines, only: [:create]
  end

  resources :segments, param: :token, path: "tasks", only: [:show] do
    member do
      post :claim
      post :complete
    end
  end

  get "pool" => "pool#index", as: :pool

  get "up" => "rails/health#show", as: :rails_health_check
end
