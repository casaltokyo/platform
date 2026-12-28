# A file of Drive from which the assistant writes the first draft of a manual. A member gives its link, ticks
# which of its tabs may be read, sees the text and sends it, and then chooses what goes into the manual.
class ManualSource < ApplicationRecord
  include Claimable
  include HasProposals

  LINK = %r{\Ahttps://docs\.google\.com/(?<kind>spreadsheets|document)/(?:u/\d+/)?d/(?<id>[\w-]{10,200})(?:[/?#]|\z)}
  LONGEST_TEXT = 60_000
  KEPT_FOR = 30.days

  belongs_to :manual

  enum :file_kind, %w[document spreadsheet].index_by(&:itself), validate: true

  before_validation -> { self.test_data = manual.test_data }, on: :create

  normalizes :text, with: -> { it.gsub("\r\n", "\n").strip }

  validates :text, presence: true, length: {maximum: LONGEST_TEXT}, on: :sending

  # What was read can name people, and nobody is going on with it.
  def self.forget_abandoned = where(updated_at: ..KEPT_FOR.ago).find_each.count(&:destroy!)

  def self.ready? = [GoogleTabsGateway, OpenRouterGateway].all? { it.ready? part: nil }

  # What a member shares a file with.
  def self.google_account = GoogleTabsGateway.current(part: nil).account

  attr_reader :link

  def link=(link)
    @link = link.to_s.strip
    match = LINK.match(@link)
    self.file_kind = match && match[:kind].singularize
    self.file_id = match && match[:id]
  end

  def given_for(_purpose) = {activity: manual.name, text:}

  # What the page has to show.
  def stage
    if failed? then "failed"
    elsif !done? then "reading"
    elsif text.nil? then "tabs"
    elsif asked&.then { it.pending? || it.in_progress? } then "asking"
    elsif asked&.done? && !asked.outdated? then "answered"
    else "text"
    end
  end

  def asked = proposals.order(:id).last

  # Each says whether it was done. Only the tabs that somebody ticked are read.
  def pick(ids)
    with_lock do
      next false unless stage == "tabs"

      chosen = tabs.pluck("id") & ids
      next false if chosen.empty?

      update! picked: chosen, state: "pending", attempts: 0, due_at: Time.current
    end && carry_out_later.present?
  end

  # This text goes to the assistant as it is, and nothing else of the file.
  def send_text(text)
    with_lock do
      next false unless stage == "text"

      self.text = text
      save(context: :sending) && propose(:manual_draft).present?
    end
  end

  def contents = Manual::Contents.new(manual, asked.answer)

  # The file has served its purpose, and what was read of it does not stay.
  def accept(names, by:)
    manual.with_lock do
      reload
      next false unless stage == "answered" && asked.accept(by:)

      contents.add names
      if names.include?("notes") && (notes = contents.notes) && !manual.notes.to_s.include?(notes)
        manual.update! notes: [manual.notes, notes].compact.join("\n\n")
      end
      destroy!
      true
    end
  end

  def finish!(**) = super(**@found)

  private

  def work
    google = GoogleTabsGateway.current(part: nil)
    @found = if picked.empty?
      listing = google.list(file_kind, file_id)
      {name: listing.name, tabs: listing.tabs.map(&:to_h)}
    else
      texts = google.read(file_kind, file_id, picked)
      {text: tabs.filter_map { |tab| "## #{tab["title"]}\n#{texts[tab["id"]]}" if texts.key?(tab["id"]) }.join("\n\n")}
    end
  end
end
