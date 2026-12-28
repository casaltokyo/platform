namespace :gestio do
  resource :accounts, path: "comptes", only: :show

  resource :grant_report, path: "justificacio", only: :show do
    resources :lines, path: "linies", param: :name, only: :show, module: :grant_reports
  end
  resources :grant_years, path: "anys-de-subvencio", only: [] do
    resource :amounts, path: "imports", only: :update, module: :grant_years
  end

  resources :activities, path: "activitats", only: [] do
    scope module: :activities do
      resource :accounts, path: "comptes", only: :show
      resource :memorandum, path: "memoria", only: :show do
        resource :sample, path: "fotos", only: :update, module: :memorandums
        resource :photo_check, path: "fotos/comprovacio", only: :create, module: :memorandums
      end
    end
  end
end
