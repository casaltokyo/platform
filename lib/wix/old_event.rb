class Wix::OldEvent < Wix::OldText
  JAPANESE = /[\p{Hiragana}\p{Katakana}\p{Han}]/

  def model = Activity
  def old_path = "/event-details/#{@data.fetch("slug")}"

  # The site does not say it. Most texts have some words in the other language.
  def language
    letters = Wix::RichContent.plain(document).presence || title
    (letters.scan(JAPANESE).size * 2 > letters.scan(/\p{L}/).size) ? "ja" : "ca"
  end

  # A cancelled one often has a copy that took place.
  def rank = [cancelled? ? 0 : 1, @data.fetch("createdDate")]

  def settings(media, **)
    {kind_name: paid? ? "paid" : "free", phase: finished? ? "recap" : "save_the_date", starts_at:, ends_at:, needs_sign_up: sign_up?,
     announced_at: @data.fetch("createdDate"), cancelled_at: (@data.fetch("updatedDate") if cancelled?), venue_id: (media.venue(**place) if place), poster_id: poster(media)}
  end

  def year = Time.zone.parse(starts_at || @data.fetch("createdDate")).year

  def counts = super.merge(without_description: nodes.empty? ? 1 : 0, without_place: place ? 0 : 1)

  private

  def nodes = @data["description"].to_h.fetch("nodes", [])

  def starts_at = @data.dig("dateAndTimeSettings", "startDate")
  def ends_at = @data.dig("dateAndTimeSettings", "endDate")
  def finished? = @data.fetch("status") == "ENDED"
  def cancelled? = @data.fetch("status") == "CANCELED"
  def paid? = @data.dig("registration", "tickets", "highestPrice", "value").to_f.positive?
  def sign_up? = @data.dig("registration", "type") != "NONE"
  def whole_cover = @data.dig("mainImage", "id")
  def settings_there = [starts_at, ends_at, cancelled?, whole_cover, place, paid?, sign_up?]

  def place
    location = @data["location"].to_h
    address = location.dig("address", "formattedAddress").presence
    {name: location["name"].presence || address, address:} if address
  end

  # The page of the old site showed the short description above the long one.
  def whole_document
    {"nodes" => (short && !words_of(nodes).include?(short.squish)) ? [paragraph(short), paragraph, *nodes] : nodes}
  end

  def short = @data["shortDescription"].presence
  def words_of(nodes) = Wix::RichContent.plain({"nodes" => nodes}).squish
  def paragraph(*words) = {"type" => "PARAGRAPH", "nodes" => words.map { {"type" => "TEXT", "textData" => {"text" => it}} }}
end
