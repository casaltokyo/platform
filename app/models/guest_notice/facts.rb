# When and where an activity is, as its guests have to know it. It answers starts_at and ends_at like the activity.
GuestNotice::Facts = Data.define(:starts_at, :ends_at, :venue_id, :name_ca, :name_ja, :address, :meeting_point_ca, :meeting_point_ja) do
  def self.of(activity, starts_at: activity.starts_at, ends_at: activity.ends_at, venue: activity.venue)
    of_venue = %w[name_ca name_ja address meeting_point_ca meeting_point_ja].to_h { [it.to_sym, venue&.public_send(it)] }
    new(starts_at:, ends_at:, venue_id: venue&.id, **of_venue)
  end

  # From a column.
  def self.from(json) = new(**json.symbolize_keys, starts_at: Time.zone.parse(json["starts_at"]), ends_at: Time.zone.parse(json["ends_at"]))

  def to_column = to_h.as_json

  def same_time?(other) = [starts_at, ends_at] == [other.starts_at, other.ends_at]
  # Another name for the same place is no change.
  def same_place?(other) = [venue_id, address] == [other.venue_id, other.address]
  def same_meeting_point?(other) = [meeting_point_ca, meeting_point_ja] == [other.meeting_point_ca, other.meeting_point_ja]
  def same?(other) = same_time?(other) && same_place?(other) && same_meeting_point?(other)

  def name(language = I18n.locale) = {ca: name_ca, ja: name_ja}.fetch(language.to_sym)
  def meeting_point(language = I18n.locale) = {ca: meeting_point_ca, ja: meeting_point_ja}.fetch(language.to_sym)
end
