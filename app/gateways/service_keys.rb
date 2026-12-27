# The keys of outside services, in the encrypted credentials under these same names.
module ServiceKeys
  def self.find(name) = Rails.application.credentials[name].presence
  def self.[](name) = find(name) || raise(KeyError, "The key #{name} is missing")

  def self.missing(names)
    Rails.configuration.x.live_services ? names.reject { find it } : []
  end
end
