namespace :gestio do
  resources :refunds, path: "devolucions", only: :index
  resources :refund_requests, path: "devolucions/peticions", only: :update
  resources :payments, path: "pagaments", only: [] do
    resource :refund, path: "devolucio", only: %i[new create], module: :payments
  end
  resources :activities, path: "activitats", only: [] do
    resource :refunds, path: "devolucions", only: %i[show create], module: :activities
  end
end
