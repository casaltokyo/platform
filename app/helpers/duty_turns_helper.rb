module DutyTurnsHelper
  # "desembre 2026 i gener 2027"
  def turn_in_words(turn) = [turn.starts_on, turn.ends_on].map { l it, format: :month }.to_sentence
end
