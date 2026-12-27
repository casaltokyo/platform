namespace :gestio do
  resources :glossary_entries, path: "glossari", only: %i[index create edit update destroy]
end
