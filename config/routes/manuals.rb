namespace :gestio do
  changes = {only: %i[create edit update destroy], path_names: {edit: "canvis"}}

  concern :planned do
    resources :budget_lines, path: "pressupost", **changes
    resources :shopping_items, path: "compres", **changes
    resources :suppliers, path: "proveidors", **changes
  end

  resources :manuals, path: "manuals", only: %i[index create show update destroy], concerns: :planned do
    resources :activities, path: "activitats", only: :create, module: :manuals
    resources :mail_texts, path: "correus", **changes
    resources :manual_tasks, path: "tasques", **changes
    resources :sources, path: "fitxers", only: %i[create destroy show], module: :manuals do
      scope module: :sources do
        resource :acceptance, path: "acceptacio", only: :create
        resource :attempt, path: "intent", only: :create
        resource :question, path: "peticio", only: :create
        resource :selection, path: "pestanyes", only: :create
        resource :stage, path: "estat", only: :show
      end
    end
  end

  resources :activities, path: "activitats", only: [], concerns: :planned do
    scope module: :activities do
      resource :budget, path: "pressupost", only: :show
      resource :manual, path: "manual", only: %i[show create update]
      resource :supplies, path: "compres", only: :show
      resources :tasks, path: "tasques", only: %i[index create]
    end
  end

  resources :expenses, path: "despeses", only: [] do
    resource :budget_line, path: "partida", only: :update, module: :expenses
  end

  resources :tasks, path: "tasques", path_names: {edit: "canvis"}, only: %i[index create edit update destroy] do
    scope module: :tasks do
      resource :assignment, path: "assignacio", only: :create
      resource :completion, path: "fet", only: %i[create destroy]
    end
  end
end
