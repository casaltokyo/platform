# Whoever may not open the file is told that it does not exist, so this is not in the workspace, which
# sends people to the form for signing in.
get "fitxers/:id", to: "private_files#show", as: :private_file

# On the server R2 answers at another address.
get "fitxers-publics/:key", to: "public_files#show", as: :public_file, format: false, constraints: {key: %r{[^/]+}} unless Rails.env.production?

namespace :gestio do
  resources :albums, path: "fotos", only: %i[index create show update destroy] do
    resources :photos, path: "imatges", only: %i[create edit update destroy]
  end
  resources :photo_choices, path: "tria-de-fotos", only: %i[index show]
  resources :photo_thumbnails, path: "miniatures", only: :index
end
