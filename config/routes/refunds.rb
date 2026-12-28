namespace :gestio do
  resources :refunds, path: "devolucions", only: :index do
    resource :other_way, path: "a-ma", only: :create, module: :refunds
  end
  resources :refund_requests, path: "devolucions/peticions", only: :update
  resources :payments, path: "pagaments", only: [] do
    resource :refund, path: "devolucio", only: %i[new create], module: :payments
  end
  resources :activities, path: "activitats", only: [] do
    resource :refunds, path: "devolucions", only: %i[show create], module: :activities
  end
end
