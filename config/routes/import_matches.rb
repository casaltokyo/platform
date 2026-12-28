namespace :gestio do
  resources :import_matches, path: "activitats-repetides", only: %i[index create]
  delete "activitats-repetides", to: "import_matches#destroy"
end
