namespace :gestio do
  resources :activities, path: "activitats", only: [] do
    resources :guest_notices, path: "avisos", module: :activities, only: %i[index create]
  end

  resources :guest_notices, path: "avisos", only: %i[show update destroy] do
    resource :sending, path: "enviament", only: :create, module: :guest_notices
  end
end
