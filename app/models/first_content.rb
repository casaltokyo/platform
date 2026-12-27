# The home page, the menu and the footer of a new site, from config/first_content.yml. Every deploy
# asks for them. The home page cannot be deleted, so once it exists nothing is written again, whatever
# the board has changed since.
class FirstContent
  FILE = Rails.root.join("config/first_content.yml")

  def self.create = Page.transaction { new.create unless Page.home.exists? }

  def self.texts = YAML.load_file(FILE)

  def self.home(language) = in_language(texts["home"], language).deep_symbolize_keys

  # Puts the home page of the file in the place of the one there is, which stays among the earlier editions.
  def self.write_home
    Page.transaction do
      page = Page.home.sole
      raise "The home page has a draft: publish it or throw it away first" if page.current_editions.any?(&:draft?)

      Edition::LANGUAGES.each do |language|
        edition = page.save_draft(language, seen: page.newest_edition(language)&.mark, by: nil, **home(language))
        edition.publish(by: nil) or raise ActiveRecord::RecordInvalid, edition
      end
      page.current_editions.select(&:outdated?).each { it.confirm_translation page.newest_edition(it.source.language).reading }
    end
  end

  # Takes the words in one language wherever there is one text for each.
  def self.in_language(content, language)
    case content
    when Array then content.map { in_language it, language }
    when Hash then (content.keys.sort == Edition::LANGUAGES.sort) ? content[language] : content.transform_values { in_language it, language }
    else content
    end
  end
  private_class_method :in_language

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
