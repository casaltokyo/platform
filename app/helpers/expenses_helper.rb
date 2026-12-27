module ExpensesHelper
  def yens(amount) = number_to_currency(amount, unit: "¥", precision: 0)

  def expense_name(expense) = expense.supplier || t("gestio.expenses.unnamed")

  # Without a file no reading is asked, and without a key neither.
  def reading_stage(expense)
    asked = expense.reading_asked
    return if asked.nil? || asked.accepted? || asked.discarded?
    return "failed" if asked.failed?

    asked.done? ? "read" : "working"
  end

  def warning_text(warning)
    details = warning.details
    case warning.kind
    when :outside_period then t("gestio.expenses.warnings.outside_period", date: l(details[:date]), year: details[:year])
    when :overcharged then t("gestio.expenses.warnings.#{details[:read] ? "above_what_was_read" : "overcharged"}", charged: yens(details[:charged]), total: yens(details[:read] || details[:total]))
    else t(warning.kind, scope: "gestio.expenses.warnings")
    end
  end

  def suggested_activities(expense)
    Expense::Suggestions.new(day: expense.issued_on || Date.current, bought: expense.description).activities
  end

  # All those of a year before and after, also the one that is chosen already.
  def other_activities(expense)
    day = expense.issued_on || Date.current
    near = Activity.dated.where(starts_at: day.prev_year.beginning_of_day..day.next_year.end_of_day).includes(:current_editions).order(starts_at: :desc, id: :desc).to_a
    chosen = expense.activity
    near.unshift(chosen) if chosen&.dated? && near.exclude?(chosen)
    near.map { [activity_with_day(it), it.id] }
  end

  def activity_with_day(activity) = "#{record_name(activity)} (#{l activity.starts_at.to_date})"

  # The last way in which this person paid is most often the next one too.
  def usual_payment_method = Expense.where(submitted_by: Current.member).where.not(payment_method: nil).order(:id).last&.payment_method

  # Whoever sends it reads "me", and the treasurer a name.
  def payment_method_name(method, expense, quick:)
    return t("gestio.expenses.payment_methods.own_pocket_of", name: expense.submitted_by.name) if method == "own_pocket" && !quick

    t method, scope: "gestio.expenses.payment_methods"
  end

  def options_of(names, scope) = names.map { [t(it, scope: "gestio.expenses.#{scope}"), it] }

  def budget_lines_in_use = Expense.where.not(budget_line: nil).distinct.order(:budget_line).pluck(:budget_line)

  # What another person saved where this one has typed something else.
  def differences(typed, saved)
    names = (OneExpense::FIELDS + OneExpense::TREASURER_FIELDS).select { typed.has_attribute?(it) && typed[it] != saved[it] }
    lines = names.map { [t(it, scope: "gestio.expenses.fields"), saved_value(it, saved[it])] }
    lines.unshift [t("gestio.expenses.fields.activity_choice"), saved.activity&.name || t("gestio.expenses.nothing")] if typed.activity_choice != saved.activity_choice
    lines
  end

  private

  def saved_value(name, value)
    case value
    when nil, "" then t("gestio.expenses.nothing")
    when true, false then t("gestio.expenses.#{value ? "yes" : "no"}")
    when Date then l(value)
    else
      scope = {category: "categories", grant_line: "lines", payment_method: "payment_methods"}[name]
      return t(value, scope: "gestio.expenses.#{scope}") if scope

      (name == :grant_year_id) ? GrantYear.find(value).name : value.to_s
    end
  end
end
