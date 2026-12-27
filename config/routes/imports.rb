namespace :gestio do
  resources :imported_records, path: "web-antiga", only: %i[index show] do
    resource :choice, path: "tria", only: %i[create destroy], module: :imported_records
    resource :notes, path: "avisos", only: :destroy, module: :imported_records
  end
end
