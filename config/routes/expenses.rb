# In the workspace also while the part is off, because the board tries it before it opens.
namespace :gestio do
  resource :expense_totals, path: "despeses/totals", only: :show
  resources :expenses, path: "despeses", path_names: {edit: "canvis"}, only: %i[index create edit update destroy] do
    scope module: :expenses do
      resource :approval, path: "aprovacio", only: :update
      resource :reading, path: "lectura", only: :show
      resource :receipt, path: "rebut", only: :update
      resource :refusal, path: "devolucio", only: :create
      resource :submission, path: "enviament", only: :update
      resource :suggestions, path: "suggeriments", only: :create
    end
  end
end
