namespace :gestio do
  root "home#show"

  resources :incidents, path: "incidencies", only: :index do
    resource :closure, path: "tancament", only: :create, module: :incidents
    resource :retry, path: "reintent", only: :create, module: :incidents
  end
  resources :parts, only: %i[index update], param: :name
end
