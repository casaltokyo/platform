# Every address of the application that answers to a GET.
module SiteAddresses
  Address = Data.define(:path, :controller) do
    def public? = controller.start_with?("public/")
  end

  LANGUAGES = [{}, {locale: "ja"}]

  # samples gives the parameters of the routes that need some, by the name of the route. Without it
  # those routes are left out.
  def self.list(samples: nil)
    routes = Rails.application.routes.routes.select { it.verb == "GET" && !it.internal && it.defaults[:controller] }

    routes.flat_map do |route|
      needed = route.required_parts.any?
      next [] if needed && samples.nil?

      params = needed ? samples.fetch(route.name) : {}
      languages = route.parts.include?(:locale) ? LANGUAGES : [{}]
      languages.map { Address.new(path: route.format({**params, **it}), controller: route.defaults[:controller]) }
    end
  end
end
