namespace :gestio do
  resources :activities, path: "activitats", only: [] do
    scope module: :activities do
      resource :guest_list, path: "llista", only: :show
      resource :guest_export, path: "llista/fitxer", only: :create
      resources :guests, path: "llista/persones", path_names: {new: "nova"}, only: %i[new create]
      resources :other_incomes, path: "ingressos", only: %i[index create destroy]
      resources :ticket_codes, path: "codis", only: %i[index create destroy]
    end
  end

  resources :bookings, path: "inscripcions", only: :destroy do
    resource :exemption, path: "gratis", only: :create, module: :bookings
  end
end
