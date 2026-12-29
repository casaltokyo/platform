# A text that the law asks for: the four pages that the footer leads to, and the sentences that a form or a
# mail shows. The Japanese one is the valid one, and the Catalan one is its translation.
#
# What the board has not said yet is in square brackets, such as [telèfon], and a text with one of these
# gaps cannot be published. Each consent points at the edition that the person read.
class LegalText < ApplicationRecord
  include PubliclyShown
  include Editioned
  include Addressed

  PAGES = {"privacy" => "privacitat", "legal_notice" => "avis-legal", "refunds" => "devolucions", "photos" => "fotos-de-les-activitats"}
  SENTENCES = %w[data_abroad confirmation_by_email newsletter contact_phone bank_account issuer places_full donation photo_sending]
  ABOUT_PRIVACY = %w[data_abroad newsletter]
  WRITTEN_BY_THE_PROGRAM = {"places_full" => ["mitjà de devolució", "activitat, persones i productes", "import", "data"]}

  FOLDER = Rails.root.join("config/legal_texts")

  shown_as "lt"

  enum :purpose, [*PAGES.keys, *SENTENCES].index_by(&:itself), validate: true

  class << self
    # Those that are missing, as drafts. Each start of the server asks for them, and what is here already
    # stays as the board left it.
    def write_missing
      transaction { (purposes.keys - pluck(:purpose)).each { |purpose| create!(purpose:).write_first_draft } }
    end

    # Each start of the server asks for this too.
    def follow_files = transaction { find_each(&:follow_files) }

    def of(purpose) = find_by!(purpose:)

    def published?(purpose) = of(purpose).edition_for(I18n.locale).present?

    # For a mail. Nil when the board has withdrawn the sentence: the mail about a booking leaves without it.
    def words_of(purpose, gaps: []) = of(purpose).edition_for(I18n.locale)&.html&.then { fill_in(purpose, it, gaps) }

    # What the program knows, in the order of WRITTEN_BY_THE_PROGRAM.
    def fill_in(purpose, html, gaps)
      values = WRITTEN_BY_THE_PROGRAM.fetch(purpose, []).zip(gaps).to_h
      html.to_str.gsub(Edition::GAP) { ERB::Util.html_escape values.fetch($1.squish) }.html_safe
    end

    def in_order = includes(:current_address, current_editions: [:source, {blocks: :rich_text_body}]).sort_by { purposes.keys.index it.purpose }
  end

  def has_page? = PAGES.key?(purpose)
  def publishable? = true
  def needed? = true
  def settings? = false
  def label = I18n.t(purpose, scope: "gestio.legal_texts.purposes", locale: :ca)
  # A form shows a sentence beside its box.
  def block_kinds = has_page? ? super : %w[text]
  def needs_words? = !has_page?
  # The board approves both languages word by word, so the assistant does not write them.
  def source_to_translate(_language) = nil
  def about_privacy? = purpose.in?(ABOUT_PRIVACY)

  # A place that became free while the text was missing was offered to nobody.
  def edition_published = Booking.offer_what_is_free

  def below_text = ("open/photo_refusals/invitation" if photos?)

  def write_first_draft
    give_address or raise ActiveRecord::RecordInvalid, self if has_page?
    %w[ja ca].each { |language| save_draft language, seen: nil, by: nil, **text_of_file(language) }
  end

  # Says what its files say now, while it is a draft in both languages and no member has saved either.
  def follow_files
    drafts = %w[ja ca].map { draft_edition it }
    return if !drafts.all? || drafts.any?(&:being_written?)

    drafts.each do |draft|
      now = text_of_file(draft.language)
      save_draft draft.language, seen: draft.mark, by: nil, **now unless draft.says?(**now)
    end
    newest_edition("ca").update! source_version: newest_edition("ja").version
  end

  def gaps(edition) = edition.in_brackets - WRITTEN_BY_THE_PROGRAM.fetch(purpose, [])

  private

  def address_word = PAGES.fetch(purpose)

  def shown_since = (created_at if has_page?)

  def text_of_file(language)
    title, body = has_page? ? page_of_file(language) : sentence_of_file(language)
    {title:, blocks: [{kind: "text", body: RegisteredAddress.current&.fill_in(body, language) || body}]}
  end

  def sentence_of_file(language)
    text = YAML.load_file(FOLDER.join("sentences.yml")).fetch(purpose)
    [text["title"][language], text["body"][language].gsub(/(?<=href=")\/privacitat(?=")/) { LegalText.of("privacy").path }]
  end

  def page_of_file(language)
    text = Nokogiri::HTML5.fragment(FOLDER.join("#{purpose}.#{language}.html").read)
    [text.at_css("h1").remove.text, text.to_html]
  end
end
