# Whoever may not open the file is told that it does not exist, so this is not in the workspace, which
# sends people to the form for signing in.
get "fitxers/:id", to: "private_files#show", as: :private_file

get "fitxers-publics/:key", to: "public_files#show", as: :public_file, format: false, constraints: {key: %r{[^/]+}}

namespace :gestio do
  resources :albums, path: "fotos", only: %i[index create show update destroy] do
    resources :photos, path: "imatges", only: %i[create edit update destroy]
  end
  resources :held_albums, path: "fotos-per-mirar", only: %i[index show update]
  resources :photo_choices, path: "tria-de-fotos", only: %i[index show]
  resources :photo_thumbnails, path: "miniatures", only: :index
end
