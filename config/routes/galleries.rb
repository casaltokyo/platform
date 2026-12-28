part :public_site do
  part :activities do
    scope "(:locale)", locale: /ja/, format: false do
      get "fotos", to: "public/galleries#index", as: :galleries
      get "activitats/:slug/fotos", to: "public/galleries#show", as: :gallery
    end
  end
end

namespace :gestio do
  resources :activities, path: "activitats", only: [] do
    resource :gallery, path: "fotos", only: %i[show create update], module: :activities do
      resource :publication, path: "publicacio", only: %i[create destroy], module: :galleries
    end
  end
  resources :photo_removals, path: "fotos-retirades", only: %i[index create]
end
