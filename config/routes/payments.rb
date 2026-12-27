# Outside the part: a payment that began before it went off still ends.
scope "(:locale)", locale: /ja/, module: :open do
  get "la-meva-inscripcio/pagament", to: "payments#new", as: :new_payment
  resource :payment, path: "la-meva-inscripcio/pagament", only: :create
  get "la-meva-inscripcio/pagament/comprovacio", to: "payments#show", as: :payment_check
  get "la-meva-inscripcio/pagament/enrere", to: "payments#leave", as: :leave_payment
  get "la-meva-inscripcio/pagament/obre", to: "payment_doors#show", as: :payment_door
end

post "hooks/stripe", to: "hooks/stripe#create"
