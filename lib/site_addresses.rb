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
      languages = route.parts.include?(:locale) ? in_each_language : [{}]
      languages.product(examples(route, samples)).map { |language, params| Address.new(path: route.format({**params, **language}), controller: route.defaults[:controller]) }
    end
  end

  # A page can read something else when a parameter that it can do without is there.
  def self.examples(route, samples)
    without = route.required_parts.empty? ? [{}] : []
    return without if samples.nil? || (route.parts - %i[locale format]).empty?

    [*without, samples.fetch(route.name)]
  end

  def self.in_each_language = [{}, *(I18n.available_locales - [I18n.default_locale]).map { {locale: it.to_s} }]
  private_class_method :examples, :in_each_language
end
