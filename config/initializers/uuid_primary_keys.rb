# Every table keyed by a string gets a UUIDv7, Active Storage's and Action Text's included.
# The 12 extra bits keep two rows made in the same millisecond in creation order.
ActiveSupport.on_load :active_record do
  before_create do
    self.id ||= SecureRandom.uuid_v7(extra_timestamp_bits: 12) if self.class.type_for_attribute(:id).type == :string
  end
end
