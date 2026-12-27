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
  SENTENCES = %w[data_abroad confirmation_by_email newsletter places_full]
  # Those that accept the privacy policy too.
  ABOUT_PRIVACY = %w[data_abroad newsletter]
  # Not gaps: the program writes them in each mail.
  WRITTEN_BY_THE_PROGRAM = {"places_full" => ["mitjà de devolució", "activitat, persones i productes", "import", "data"]}

  FOLDER = Rails.root.join("config/legal_texts")
  GAP = /[\[［]([^\]］]+)[\]］]/

  shown_as "lt"

  enum :purpose, [*PAGES.keys, *SENTENCES].index_by(&:itself), validate: true

  class << self
    # Those that are missing, as drafts. Each start of the server asks for them, and what is here already
    # stays as the board left it.
    def write_missing
      transaction { (purposes.keys - pluck(:purpose)).each { |purpose| create!(purpose:).write_first_draft } }
    end

    def of(purpose) = find_by!(purpose:)

    def in_order = includes(:current_address, :live_editions, current_editions: [:source, :blocks]).sort_by { purposes.keys.index it.purpose }
  end

  def has_page? = PAGES.key?(purpose)
  def needed? = true
  def settings? = false
  def label = I18n.t(purpose, scope: "gestio.legal_texts.purposes", locale: :ca)
  def about_privacy? = purpose.in?(ABOUT_PRIVACY)

  def below_text = ("open/photo_refusals/invitation" if photos?)

  def write_first_draft
    give_address or raise ActiveRecord::RecordInvalid, self if has_page?
    %w[ja ca].each { |language| save_draft language, seen: nil, by: nil, **first_text(language) }
  end

  def gaps(edition)
    edition.load_texts
    edition.words.scan(GAP).flatten.map(&:squish).uniq - WRITTEN_BY_THE_PROGRAM.fetch(purpose, [])
  end

  private

  def address_word = PAGES.fetch(purpose)

  # Always there, as far as the page is.
  def shown_since = (created_at if has_page?)

  def first_text(language)
    return first_page(language) if has_page?

    text = YAML.load_file(FOLDER.join("sentences.yml")).fetch(purpose)
    {title: text["title"][language], blocks: [{kind: "text", body: text["body"][language]}]}
  end

  def first_page(language)
    text = Nokogiri::HTML5.fragment(FOLDER.join("#{purpose}.#{language}.html").read)
    {title: text.at_css("h1").remove.text, blocks: [{kind: "text", body: text.to_html}]}
  end
end
