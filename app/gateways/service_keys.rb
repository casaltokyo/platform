# The keys of outside services, in the encrypted credentials under these same names.
module ServiceKeys
  def self.[](name) = Rails.application.credentials[name].presence || raise(KeyError, "The key #{name} is missing")

  # Where the fakes answer, nothing needs a key.
  def self.missing(names)
    Rails.configuration.x.live_services ? names.select { Rails.application.credentials[it].blank? } : []
  end
end
