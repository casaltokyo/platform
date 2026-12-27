Rails.application.routes.draw do
  get "up", to: "rails/health#show", as: :rails_health_check

  # Each part of the platform has its own file in config/routes.
  Rails.root.glob("config/routes/*.rb").sort.each { draw it.basename(".rb").to_s }

  # Last, because it takes every address that is left outside the workspace: the pages, and the redirects
  # from old addresses.
  part :public_site do
    get "(:locale)/*path", to: "public/pages#show", locale: /ja/, constraints: {path: %r{(?!gestio/).+}}, format: false, as: :page
  end
end
