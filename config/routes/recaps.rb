namespace :gestio do
  resources :activities, path: "activitats", only: [] do
    resource :recap, path: "com-ha-anat", only: %i[show update], module: :activities do
      resource :post, path: "noticia", only: :create, module: :recaps
    end
  end
end
