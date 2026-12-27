namespace :gestio do
  resources :payments, path: "pagaments", only: %i[index create destroy]
end
