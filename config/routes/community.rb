part :public_site do
  part :community_page do
    scope "(:locale)", locale: /ja/, format: false do
      get "comunitat", to: "public/announcements#index", as: :announcements
    end
  end
end

part :community_page do
  scope "(:locale)", locale: /ja/, module: :open do
    get "comunitat/peticio", to: "announcement_requests#new", as: :new_announcement_request
    resource :announcement_request, path: "comunitat/peticio", only: :create
    get "comunitat/peticio/rebuda", to: "announcement_requests#show", as: :announcement_request_sent
  end
end

# The texts of an announcement have their routes next to those of pages and posts.
namespace :gestio do
  resources :announcements, path: "anuncis", only: [] do
    resource :approval, path: "aprovacio", only: %i[create destroy], module: :announcements
  end
end
