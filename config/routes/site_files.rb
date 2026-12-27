namespace :gestio do
  resources :site_files, path: "fitxers", only: %i[index create destroy]
end
