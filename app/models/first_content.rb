# The pages that a new site begins with, its menu and its footer, from config/first_content.yml. Every deploy
# asks for them. These pages cannot be deleted, so once one exists it is not written again, whatever the board
# has changed since.
class FirstContent
  FILE = Rails.root.join("config/first_content.yml")

  # Each has a form of ours.
  PAGES_WITH_FORM = {"contact" => "/contacte", "donations" => "/donatius"}

  def self.create
    Page.transaction do
      new.create unless Page.home.exists?
      PAGES_WITH_FORM.each { |purpose, path| create_page_with_form(purpose, path) unless Page.exists?(purpose:) }
    end
  end

  def self.texts = YAML.load_file(FILE, aliases: true)

  def self.home(language) = page("home", language)

  def self.page(name, language) = in_language(texts[name], language).deep_symbolize_keys

  # One that the board has made at that address becomes the page with the form, with the words that it has.
  def self.create_page_with_form(purpose, path)
    theirs = Address.current.find_by(path:)&.owner
    return theirs.update!(purpose:, hidden_at: nil) if theirs.is_a?(Page)

    page = Page.create!(purpose:)
    page.move_to(path, take: true) or raise ActiveRecord::RecordInvalid, page
    publish page
  end
  private_class_method :create_page_with_form

  def self.publish(page)
    Edition::LANGUAGES.each do |language|
      edition = page.save_draft(language, seen: page.newest_edition(language)&.mark, by: nil, **self.page(page.purpose, language))
      edition.publish(by: nil) or raise ActiveRecord::RecordInvalid, edition
    end
  end
  private_class_method :publish

  # Puts the home page of the file in the place of the one there is, which stays among the earlier editions.
  def self.write_home
    Page.transaction do
      page = Page.home.sole
      raise "The home page has a draft: publish it or throw it away first" if page.current_editions.any?(&:draft?)

      publish page
      page.current_editions.select(&:outdated?).each { it.confirm_translation page.newest_edition(it.source.language).reading }
    end
  end

  # Takes the words in one language wherever there is one text for each.
  def self.in_language(content, language)
    case content
    when Array then content.map { in_language it, language }
    when Hash then (content.keys.all? { it.in? Edition::LANGUAGES }) ? content.fetch(language) : content.transform_values { in_language it, language }
    else content
    end
  end

  def create
    home = Page.create!(purpose: "home")
    home.move_to("/") or raise ActiveRecord::RecordInvalid, home
    self.class.write_home
    self.class.texts.slice(*MenuEntry.areas.keys).each { |area, entries| create_entries entries, area: }
  end

  private

  def create_entries(entries, area:, parent: nil)
    entries.each do |entry|
      created = MenuEntry.create!(area:, parent:, link: entry["link"], name_ca: entry["ca"], name_ja: entry["ja"])
      create_entries entry.fetch("entries", []), area:, parent: created
    end
  end
end
