part :public_site do
  part :activities do
    scope "(:locale)", locale: /ja/, format: false do
      get "activitats", to: "public/activities#index", as: :activities
      # The first page has one address, without a number.
      get "activitats/pagina/:page", to: "public/activities#index", as: :activities_page, page: /[2-9]|[1-9]\d{1,3}/
      get "activitats/:slug", to: "public/activities#show", as: :activity
    end
  end
end

# The texts of an activity have their routes next to those of pages and posts.
namespace :gestio do
  resources :activities, path: "activitats", only: [] do
    scope module: :activities do
      resource :phase, path: "fase", only: :update
      resource :cancellation, path: "anullacio", only: %i[create destroy]
    end
  end
  resources :venues, path: "llocs", path_names: {new: "nou", edit: "canvis"}, except: :show
  resources :series, path: "series", path_names: {edit: "canvis"}, only: %i[index create edit update destroy]
  resources :grant_years, path: "anys-de-subvencio", only: %i[index create update]
end
