namespace :gestio do
  resources :activities, path: "activitats", only: [] do
    resource :social_post, path: "xarxes", only: %i[show create], module: :activities
  end

  resources :social_drafts, path: "xarxes/textos", only: %i[show update] do
    scope module: :social_drafts do
      resource :posting, path: "publicacio", only: %i[create destroy]
      resource :proposal, path: "proposta", only: %i[show create update destroy]
      resource :takedown, path: "retirada", only: :create
    end
  end
  resources :social_posts, path: "xarxes", only: %i[index update] do
    scope module: :social_posts do
      resource :photo_check, path: "revisio", only: :create
      resources :pictures, path: "imatges", only: :show, param: :network
    end
  end
end
