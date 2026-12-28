part :photo_uploads do
  scope "(:locale)", locale: /ja/, format: false do
    get "envia-fotos", to: "open/photo_senders#new", as: :photo_sender
    post "envia-fotos", to: "open/photo_senders#create"
    get "envia-fotos/tria", to: "open/photo_uploads#new", as: :photo_uploads
    post "envia-fotos/tria", to: "open/photo_uploads#create"
  end
end

namespace :gestio do
  resources :activities, path: "activitats", only: [] do
    resource :photo_link, path: "enllac-de-fotos", only: %i[create destroy], module: :activities
  end
end
