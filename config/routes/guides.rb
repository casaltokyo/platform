namespace :gestio do
  resources :guides, path: "guies", only: %i[index show]
end
