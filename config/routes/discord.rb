# The hook stays outside the part: Discord tries it before the part can be switched on.
post "hooks/discord", to: "hooks/discord#create"

namespace :gestio do
  resource :discord_account, path: "discord", only: %i[show create destroy]
end
