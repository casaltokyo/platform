part :public_site do
  scope "(:locale)", locale: /ja/, format: false do
    part :activities do
      get "calendari", to: "public/calendars#show", as: :calendar
    end

    # People subscribe to it once and keep it for years, so this address does not change, and it answers
    # without any activity while that part is off.
    get "calendari.ics", to: "public/calendar_feeds#show", as: :calendar_feed, defaults: {format: :ics}
  end
end

namespace :gestio do
  resources :calendars, path: "calendaris", only: :index
end
