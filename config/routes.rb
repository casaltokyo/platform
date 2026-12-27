Rails.application.routes.draw do
  get "up", to: "rails/health#show", as: :rails_health_check

  # Each part of the platform has its own file in config/routes.
  Rails.root.glob("config/routes/*.rb").sort.each { draw it.basename(".rb").to_s }
end
