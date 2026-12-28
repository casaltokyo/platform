scope "(:locale)", locale: /ja/, module: :open do
  get "donatius/import", to: "donations#new", as: :new_donation
  resource :donation, path: "donatius/import", only: :create
end
