# Outside the part of the public site: the board looks at the page of the photos before that is on.
scope "(:locale)", locale: /ja/, module: :open do
  resource :photo_refusal, path: "no-vull-sortir-a-les-fotos", path_names: {new: "formulari"}, only: %i[new create show]
end

namespace :gestio do
  resources :contacts, path: "contactes", path_names: {new: "nou", edit: "canvis"} do
    scope module: :contacts do
      resources :addresses, path: "correus", only: %i[create destroy]
      resource :family, path: "familia", only: :create
      resource :merge, path: "unio", path_names: {new: "nova"}, only: %i[new create]
    end
  end
  # With POST, so that a name that somebody looks for stays out of the addresses and the logs.
  resource :contact_search, path: "cerca-de-contactes", only: :create

  resources :families, path: "families", only: :show do
    scope module: :families do
      resources :adults, path: "adults", only: %i[create destroy]
      resources :children, path: "criatures", path_names: {new: "nova", edit: "canvis"}, only: %i[new create edit update destroy]
    end
  end

  resources :photo_refusals, path: "negatives-a-les-fotos", only: %i[index create] do
    resource :lifting, path: "aixecament", only: :create, module: :photo_refusals
  end
end
