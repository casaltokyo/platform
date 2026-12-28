module AccountsHelper
  def euros(amount) = number_to_currency(amount, unit: "€", precision: 2)

  # A line at 59.96% is not at 60% yet.
  def share_in_words(share) = number_to_percentage((share * 100).floor(1), precision: 1, strip_insignificant_zeros: true, format: "%n%")

  def settlement_name(settlement)
    home = settlement.income_in
    return record_name(settlement.activity) unless home

    safe_join [record_name(settlement.activity), tag.span(home.is_a?(GrantYear) ? t("gestio.grant_reports.income_in_year", year: home.name) : t("gestio.grant_reports.income_in_line", line: home), class: "block text-sm text-quiet")]
  end
end
