scope "(:locale)", locale: /ja/, module: :open do
  part :newsletter do
    get "butlleti", to: "subscriptions#new", as: :new_subscription
    resource :subscription, path: "butlleti", only: :create
    get "butlleti/correu", to: "subscriptions#show", as: :subscription_sent
    resource :subscription_confirmation, path: "butlleti/confirmacio", only: %i[show create]
  end

  # Outside the part, because people can leave also while it is off.
  resource :preferences, path: "butlleti/temes", only: %i[show update]
  resource :newsletter_departure, path: "butlleti/baixa", only: %i[show create]
end

namespace :gestio do
  resource :registered_address, path: "adreca-registrada", only: %i[show create update]
  resources :contacts, only: [] do
    resource :subscription, path: "butlleti", only: :destroy, module: :contacts
  end
end

post "hooks/postmark", to: "hooks/postmark#create"
