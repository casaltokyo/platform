# Outside any part: the board signs in before the public site is on.
scope "(:locale)", locale: /ja/, module: :open do
  get "entra", to: "access_codes#new", as: :sign_in
  post "entra", to: "access_codes#create"
  get "entra/codi", to: "access_codes#show", as: :access_code
  patch "entra/codi", to: "access_codes#update"
  resource :access_link, path: "entra/enllac", only: %i[show create]
  resource :passkey_session, path: "entra/clau", only: :create
  get "entra/clau", to: "passkey_sessions#new", as: :new_passkey_session, defaults: {format: :json}

  resource :session, path: "sessio", only: :destroy
  resource :account, path: "compte", only: :show
  resources :passkeys, path: "compte/claus", path_names: {new: "nova"}, only: %i[new create destroy]
end

namespace :gestio do
  resources :members, path: "membres", only: %i[index create destroy]
end
