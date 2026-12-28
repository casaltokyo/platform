scope "(:locale)", locale: /ja/, module: :open do
  # Outside the part: while it is off, the form writes to the mail of the board.
  get "contacte/missatge", to: "contact_messages#new", as: :new_contact_message
  resource :contact_message, path: "contacte/missatge", only: :create
  get "contacte/missatge/rebut", to: "contact_messages#show", as: :contact_message_sent
end

namespace :gestio do
  resource :duty_rota, path: "guardies", only: %i[show update]
  resource :conversations_clearance, path: "bustia/tancament", only: :create, controller: "conversations/clearances"
  resources :conversations, path: "bustia", only: %i[index show destroy] do
    scope module: :conversations do
      resource :answer, path: "resposta", only: :create
      resource :reading, path: "lectura", only: :show
      resource :responsibility, path: "responsable", only: :update
      resource :settlement, path: "tancament", only: %i[create destroy]
    end
  end
end

post "hooks/postmark_inbound", to: "hooks/postmark_inbound#create"
