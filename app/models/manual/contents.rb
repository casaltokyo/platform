# What a manual can be given at once, from a file of the board or from an answer of the assistant: the notes, and
# a list of rows for each kind of piece.
class Manual::Contents
  LISTS = {"tasks" => :manual_tasks, "budget" => :budget_lines, "shopping" => :shopping_items, "suppliers" => :suppliers, "mails" => :mail_texts}

  def initialize(manual, content)
    @manual, @content = manual, content
  end

  # Pieces that are not saved, by a name that stays the same for the same content. A detail that cannot be
  # kept, such as a telephone without numbers, is left out, and so is a piece that has none without it.
  def pieces
    @_pieces ||= LISTS.flat_map { |name, list|
      rows_of(name).each_with_index.filter_map { |row, index| ["#{name}-#{index}", it_can_keep(list, row)] }
    }.to_h.compact
  end

  def notes = @content["notes"].to_s.strip.presence

  # What the manual has already, which the board may have corrected, stays as it is.
  def new?(piece) = list_of(piece).none? { same? it, piece }

  # Adds those of the pieces whose names are given.
  def add(names)
    pieces.slice(*names).each_value do |piece|
      next unless new?(piece)

      piece.save!
      # The same can be twice in one answer.
      list_of(piece).reset
    end
  end

  # Adds all, and stops at the first that is not right. Says how many of each it added.
  def add_all
    LISTS.to_h do |name, list|
      [name, rows_of(name).count { |row| new?(association(list).klass.new(row)) && association(list).create!(row) }]
    end
  end

  private

  def rows_of(name) = @content.fetch(name, [])

  def association(list) = @manual.public_send(list)

  def list_of(piece) = association(piece.model_name.plural)

  # Two tasks can have one name and different days.
  def same?(one, other)
    Contact.fold(one.name) == Contact.fold(other.name) && (!one.is_a?(ManualTask) || one.days_before == other.days_before)
  end

  def it_can_keep(list, row)
    owner = association(list).klass.reflect_on_association(:owner) ? :owner : :manual
    piece = association(list).klass.new(**row, owner => @manual)
    return piece if piece.valid? || !new?(piece)

    # A number of people says nothing without a quantity.
    piece.people = nil if piece.is_a?(ShoppingItem) && piece.errors.include?(:quantity)
    (piece.errors.attribute_names - %i[name]).each { piece[it] = piece.class.column_defaults[it.to_s] }
    piece if piece.valid?
  end
end
