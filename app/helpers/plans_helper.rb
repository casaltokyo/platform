module PlansHelper
  def due_in_words(task)
    day = l(task.due_on, format: :weekday)
    days = (task.due_on - Date.current).to_i
    return day if task.done?

    t side_of(days), scope: "gestio.tasks.due", count: days.abs, day:
  end

  def done_by_in_words(task) = task.done_by ? t("gestio.tasks.done_by", name: task.done_by.name) : t("gestio.tasks.done_by_application")

  # The board first, and then who is not of it.
  def people_of(task) = [*task.people.map(&:name), task.role].compact.to_sentence.presence || t("gestio.tasks.nobody")

  def days_before_in_words(days)
    return if days.nil?

    t side_of(days), scope: "gestio.manual_tasks.days", count: days.abs
  end

  # The same day of the first year that is still to come.
  def next_time(activity) = (1..).lazy.map { activity.starts_at.advance(years: it) }.find(&:future?)

  def members_to_choose(*chosen) = Member.current.order(:name).to_a | chosen.compact

  def amount_to_buy(item, people = nil)
    quantity = item.quantity_for(people) || item.quantity or return
    [number_with_precision(quantity, precision: 2, strip_insignificant_zeros: true), item.unit].compact.join(" ")
  end

  # One line about what a manual or an activity has, for the page that compares them.
  def piece_in_words(piece)
    kind = piece.is_a?(ManualTask) ? "task" : piece.model_name.element
    detail = piece.respond_to?(:days_before) ? days_before_in_words(piece.days_before) : (yens(piece.planned) if piece.try(:planned))
    t "gestio.activities.manuals.pieces.#{kind}", name: [piece.name, detail].compact.join(" · ")
  end

  # Who a member shares a file of Drive with, so that the platform can read it.
  def google_account = ManualSource.google_account

  def source_name(source) = source.name || t("gestio.manuals.sources.unnamed.#{source.file_kind}")

  # A piece that the assistant proposes, under the title of its kind.
  def drafted_in_words(piece)
    detail = case piece
    when ManualTask, MailText then days_before_in_words(piece.days_before)
    when BudgetLine then (yens(piece.planned) if piece.planned)
    when ShoppingItem then amount_to_buy(piece)
    when Supplier then piece.supplies
    end
    [piece.name, detail].compact_blank.join(" · ")
  end

  def what_else_it_says(piece)
    lines = case piece
    when ManualTask then [piece.role, piece.details]
    when ShoppingItem then [(t("gestio.manuals.sources.for_people", count: piece.people) if piece.people), piece.note]
    when Supplier then [piece.phone, piece.email_address, piece.link, piece.note]
    when MailText then piece.bodies.values
    else [piece.note]
    end
    lines.compact_blank.join("\n")
  end

  private

  def side_of(days) = %w[zero positive negative][days <=> 0]
end
