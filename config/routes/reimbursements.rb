namespace :gestio do
  resources :outside_entities, path: "altres-entitats", only: %i[index create show update destroy] do
    resources :links, path: "enllacos", only: %i[create destroy], module: :outside_entities
  end
  resources :reimbursements, path: "reemborsaments", only: %i[index show] do
    resource :payment, path: "pagament", only: %i[create destroy], module: :reimbursements
  end
end

part :expenses do
  scope "(:locale)", locale: /ja/, module: :open do
    resources :outside_expenses, path: "rebuts", only: %i[index create show update destroy]
  end
end
