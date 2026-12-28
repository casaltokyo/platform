namespace :gestio do
  resource :stripe_comparison, path: "comparacio-amb-stripe", only: :show
  resources :changes_exports, path: "canvis-des-de", only: %i[index create]
end
