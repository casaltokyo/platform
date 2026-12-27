# Every address of the application that answers to a GET, without those of a part that is off.
module SiteAddresses
  Address = Data.define(:path, :controller) do
    def public? = controller.start_with?("public/")
  end

  # samples gives the parameters of the routes that need some, by the name of the route. Without it
  # those routes are left out.
  def self.list(samples: nil)
    routes = Rails.application.routes.routes.select { it.verb.match?(/GET|\A\z/) && !it.internal && it.defaults[:controller] }
      .select { it.app.matches? ActionDispatch::Request.empty }

    routes.flat_map do |route|
      needed = route.required_parts.any?
      next [] if needed && samples.nil?

      params = needed ? samples.fetch(route.name) : {}
      languages = route.parts.include?(:locale) ? in_each_language : [{}]
      languages.map { Address.new(path: route.format({**params, **it}), controller: route.defaults[:controller]) }
    end
  end

  def self.in_each_language = [{}, *(I18n.available_locales - [I18n.default_locale]).map { {locale: it.to_s} }]
  private_class_method :in_each_language
end
