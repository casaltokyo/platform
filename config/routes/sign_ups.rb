scope "(:locale)", locale: /ja/, module: :open do
  part :sign_ups do
    get "activitats/:slug/inscripcio", to: "places#show", as: :places
    get "activitats/:slug/inscripcio/dades", to: "bookings#new", as: :new_booking
    post "activitats/:slug/inscripcio/dades", to: "bookings#create", as: :bookings
  end

  # Outside the part, because whoever has signed up can still cancel while it is off.
  resource :booking, path: "la-meva-inscripcio", only: :show
  resource :booking_confirmation, path: "la-meva-inscripcio/confirmacio", only: :create
  resource :booking_change, path: "la-meva-inscripcio/canvis", only: %i[update destroy]
end
