module AccountsHelper
  def euros(amount) = number_to_currency(amount, unit: "€", precision: 2)

  # A line at 59.96% is not at 60% yet.
  def share_in_words(share) = number_to_percentage((share * 100).floor(1), precision: 1, strip_insignificant_zeros: true, format: "%n%")
end
