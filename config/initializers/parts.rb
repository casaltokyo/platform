require "part_routes"

ActionDispatch::Routing::Mapper.include PartRoutes

# Only when a server starts. Building the assets, creating the database and the console have to work
# without keys and without tables.
Rails.application.server { Part.check_keys! if Rails.configuration.x.live_services }
