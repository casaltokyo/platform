# The payment stays open while the parts are off: one that began before still ends.
scope "(:locale)", locale: /ja/, module: :open do
  get "donatius/import", to: "donations#new", as: :new_donation
  resource :donation, path: "donatius/import", only: :create
  get "donatius/pagament", to: "donations/payments#new", as: :new_donation_payment
  resource :donation_payment, path: "donatius/pagament", only: :create, controller: "donations/payments"
  get "donatius/pagament/comprovacio", to: "donations/payments#show", as: :donation_payment_check
  get "donatius/pagament/obre", to: "donations/payment_doors#show", as: :donation_payment_door
end
