# A page of help for the members, with the words of the screen in it. They are written in config/guides.yml.
class Guide < Data.define(:name, :title, :at_wix, :tasks, :good_to_know)
  FILE = Rails.root.join("config/guides.yml")
  # A text of the screen, by its key.
  WORDS = /\[\[(.+?)\]\]/

  def self.all = YAML.load_file(FILE).map { new(**it) }
  def self.find(name) = all.find { it.name == name } || raise(ActiveRecord::RecordNotFound)

  def to_param = name

  def texts = [title, at_wix, *tasks.flat_map { [it["title"], *it["steps"]] }, *good_to_know]
end
