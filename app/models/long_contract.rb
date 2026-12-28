# Classes of a language that cost more than this and last more than this, both at once, are a long contract for
# Japanese law: it asks for a written contract, eight days to withdraw and a limit on what may be kept. The Casal does
# not sell them. The price counts with everything that has to be bought with the classes.
module LongContract
  HIGHEST_PRICE = 50_000
  LONGEST = 2.months
  # Nine weeks are more than two months whenever they begin.
  LONGEST_IN_WEEKS = 8

  def self.between?(from, to, price:) = price > HIGHEST_PRICE && to > from + LONGEST
  def self.of_weeks?(weeks, price:) = price > HIGHEST_PRICE && weeks > LONGEST_IN_WEEKS

  # Only members read it.
  def self.refusal(*) = I18n.t("gestio.long_contract", locale: :ca)
end
