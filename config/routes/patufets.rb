part :public_site do
  part :activities do
    get "(:locale)/patufets/programacio", to: "public/programmes#show", as: :programme, locale: /ja/, format: false
  end
end

# Outside any part: a family can always see what the Casal keeps about its children.
scope "(:locale)", locale: /ja/, module: :open do
  resource :family, path: "compte/familia", only: :show
  get "patufets/llista", to: "session_sheets#show", as: :session_sheet
  resource :family_messages_stop, path: "patufets/correus", only: %i[show create destroy]
  resources :children, path: "compte/familia/criatures", path_names: {new: "nova", edit: "canvis"}, only: %i[new create edit update]
end

namespace :gestio do
  resources :terms, path: "patufets", only: %i[index create show update destroy] do
    resources :sessions, path: "sessions", only: :create, module: :terms
    resource :calendar_notice, path: "calendari", only: :create, module: :terms
  end

  resources :activities, path: "activitats", only: [] do
    resource :details_notice, path: "detalls", only: :create, module: :activities
    resources :sheet_links, path: "llistes", only: %i[create destroy], module: :activities
  end
end
