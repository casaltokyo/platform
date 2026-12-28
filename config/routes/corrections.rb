namespace :gestio do
  resource :decided_corrections, path: "correccions/decidides", only: :show
  resource :corrections_approval, path: "correccions/aprovacio", only: :create, controller: "corrections/approvals"
  resources :corrections, path: "correccions", path_names: {edit: "canvis"}, only: %i[index show edit update] do
    scope module: :corrections do
      resource :refusal, path: "rebuig", only: %i[create destroy]
      resource :renewal, path: "renovacio", only: :create
    end
  end
end
