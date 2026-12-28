part :public_site do
  part :activities do
    get "(:locale)/patufets/programacio", to: "public/programmes#show", as: :programme, locale: /ja/, format: false
  end
end

# Outside any part: a family can always see what the Casal keeps about its children.
scope "(:locale)", locale: /ja/, module: :open do
  resource :family, path: "compte/familia", only: :show
  resources :children, path: "compte/familia/criatures", path_names: {new: "nova", edit: "canvis"}, only: %i[new create edit update]
end

namespace :gestio do
  resources :terms, path: "patufets", only: %i[index create show update destroy] do
    resources :sessions, path: "sessions", only: :create, module: :terms
  end
end
