# Fixture ids are UUIDv7s from 1970, so a row a test creates always sorts after them
# and Model.last returns it.
module FixtureUuids
  def identify(label, column_type = :integer)
    return super unless column_type.in? %i[string uuid]
    hex = Digest::SHA256.hexdigest label.to_s
    "00000000-0000-7#{hex[0, 3]}-8#{hex[3, 3]}-#{hex[6, 12]}"
  end
end
ActiveSupport.on_load(:active_record_fixture_set) { singleton_class.prepend FixtureUuids }
