# The text of a draft from what the activity says, without the assistant.
class SocialDraft::Wording
  # In characters. The whole text is on the page.
  LONGEST_OPENING = 600
  # Less than this of the text says nothing.
  SHORTEST_OPENING = 40
  # What goes first when all of it does not fit.
  LEFT_OUT_FIRST = %i[opening price sign_up place]
  # What the assistant reads of the page, in characters.
  LONGEST_READ = 6_000

  def initialize(draft)
    @draft = draft
    @activity = draft.activity
    @network = draft.network_of
    @phase = draft.social_post.phase
    @edition = @activity.edition_for(draft.language)
  end

  def to_s
    parts = {title:, date:, place:, opening: nil, price:, sign_up:, address:}
    LEFT_OUT_FIRST.each { fits?(parts) ? break : parts[it] = nil }
    parts[:title] = @network.shorten(title, to: @network.longest - length_of(parts.merge(title: "")) - 1) unless fits?(parts)
    join parts.merge(opening: opening_for(parts))
  end

  # For the assistant, which writes no address: the platform puts it below.
  def facts
    {network: @network.label, write_in: @draft.language, longest: longest_answer, phase: @phase, title:, date:, place:, price:, sign_up:,
     text: @edition&.words.to_s.truncate(LONGEST_READ, separator: " ")}
  end

  def address = @activity.page_url(@draft.language)

  private

  def title = @edition&.name.to_s
  def date = (say { |helpers| helpers.activity_times @activity } unless recap?)
  def place = (@activity.venue&.name(@draft.language) unless recap?)
  def recap? = @phase == "recap"

  def price
    return unless @phase == "details"

    say do |helpers|
      # Products are on the page.
      bands = @activity.rates.reject(&:product?)
      next (I18n.t("public.activities.prices.free_of_charge") if @activity.rates.none?) if bands.none? || bands.all? { it.price.zero? }

      prices = bands.map { "#{helpers.rate_name it} #{helpers.yen it.price}" }
      I18n.t "social_drafts.price", prices: prices.join(I18n.t("social_drafts.between_prices"))
    end
  end

  def sign_up
    case @phase
    when "save_the_date" then say { I18n.t "public.activities.status.save_the_date" }
    when "details" then say { |helpers| helpers.sign_up_status(@activity) if @activity.sign_up_state }
    end
  end

  # One in the other language would be read as a mistake.
  def opening_for(parts)
    return unless @edition&.language == @draft.language

    @edition.load_texts
    words = @edition.shown_blocks.grep(Block::Text).filter_map { it.words.presence }.first or return
    room = [LONGEST_OPENING, @network.left_in(join(parts.merge(opening: "")))].compact.min
    @network.shorten(words, to: room) if room >= SHORTEST_OPENING
  end

  def longest_answer
    return 1_000 unless @network.longest

    room = @network.left_in("\n\n#{address}")
    # Half of what is left for Japanese on X, and some margin, because a model does not count well.
    room /= 2 if @network.name == "x" && @draft.language == "ja"
    [room * 9 / 10, 1_000].min
  end

  def fits?(parts) = @network.longest.nil? || length_of(parts) <= @network.longest
  def length_of(parts) = @network.length_of(join(parts))

  # An empty part still takes its line, to know how much is left for it.
  def join(parts)
    facts = parts.slice(:date, :place, :price).compact.values.join("\n").presence
    [parts[:title], facts, *parts.values_at(:opening, :sign_up, :address)].compact.join("\n\n")
  end

  def say = I18n.with_locale(@draft.language) { yield ApplicationController.helpers }
end
