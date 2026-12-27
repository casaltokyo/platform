# Writes a manual from a YAML file, which stays outside the repository because it is of the board:
#
#   series: Castanyada
#   notes: |
#     El que convé saber.
#   tasks:
#     - {name: Reservar el local, days_before: 365, role: Voluntaris, details: Truca al matí.}
#   budget:
#     - {name: Local, price: 20000, quantity: 1, note: Es paga abans.}
#   shopping:
#     - {name: Castanyes, quantity: 5, unit: kg, people: 40, note: Congelades.}
#   suppliers:
#     - {name: Fruiteria, supplies: Castanyes, phone: 03-0000-0000, email_address: a@example.com, link: https://example.com, note: Tanca dilluns.}
#   mails:
#     - {name: Recordatori, days_before: 3, body_ca: Fins aviat!, body_ja: お待ちしています。}
#
# It adds what the manual has not. What is there already, which the board may have corrected, stays as it is.
class Manual::FileLoader
  LISTS = {"tasks" => :manual_tasks, "budget" => :budget_lines, "shopping" => :shopping_items, "suppliers" => :suppliers, "mails" => :mail_texts}

  attr_reader :manual

  def initialize(path)
    @content = YAML.safe_load_file(path)
    unknown = @content.keys - ["series", "notes", *LISTS.keys]
    raise ArgumentError, "Unknown lists: #{unknown.join ", "}" if unknown.any?
  end

  # Says how many of each it added.
  def load
    Manual.transaction do
      @manual = Manual.create_or_find_by!(series: Series.find_or_create_by!(name: @content.fetch("series")))
      @manual.update! notes: @content["notes"] unless @manual.notes
      LISTS.transform_values { |list| add @content.fetch(list_name(list), []), @manual.public_send(list) }
    end
  end

  private

  def list_name(list) = LISTS.key(list)

  def add(rows, list)
    before = list.to_a
    rows.count { |row| before.none? { same?(it, row) } && list.create!(row) }
  end

  # Two tasks can have one name and different days.
  def same?(piece, row)
    Contact.fold(piece.name) == Contact.fold(row.fetch("name")) && (!piece.is_a?(ManualTask) || piece.days_before == row["days_before"])
  end
end
