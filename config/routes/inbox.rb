scope "(:locale)", locale: /ja/, module: :open do
  # Outside the part: while it is off, the form writes to the mail of the board.
  resource :contact_message, path: "contacte/missatge", path_names: {new: "formulari"}, only: %i[new create show]
end

namespace :gestio do
  resources :conversations, path: "bustia", only: %i[index show destroy] do
    scope module: :conversations do
      resource :answer, path: "resposta", only: :create
      resource :responsibility, path: "responsable", only: :update
      resource :settlement, path: "tancament", only: %i[create destroy]
    end
  end
end
