# What the assistant said of a message: a proposal, and no fact.
class Message::Reading
  TOPICS = %w[activities advertising classes collaboration payment report spread_the_word other]
  LONGEST_SUMMARY = 200
  GAP = /[\[［][^\[\]［］]+[\]］]/
  # What a mail program can make a link of, also without http.
  LINK = %r{://|@|www\.|[[:alnum:]-]\.[[:alpha:]]{2}}i

  attr_reader :id

  def initialize(proposal)
    @id, @answer = proposal.id, proposal.answer
  end

  def topic = @answer["topic"]
  def needs_answer? = @answer["needs_answer"]
  def urgent? = needs_answer? && @answer["urgent"]
  def summary = @answer["summary"].squish.truncate(LONGEST_SUMMARY).presence

  # A message can ask for a link to be put in the answer, which would leave with the name of the Casal.
  def draft = (@answer["draft"].presence&.first(Message::LONGEST_ANSWER) if needs_answer? && only_our_addresses?)

  def draft_in_catalan = (@answer["draft_in_catalan"].presence if draft)

  # What the draft left for a person to fill in, and is still there.
  def gap_in(text) = draft.to_s.scan(GAP).find { text.include? it }

  private

  # Ours are taken out first, with a letter in their place: what goes on after one of them is not ours.
  def only_our_addresses?
    ours = %r{#{Regexp.escape Addressed.site}[\w/-]*|(?<![\w\p{Latin}!#$%&'*+/=?^`{|}~.-])#{Regexp.escape InboundMail::OURS}}
    @answer.values_at("draft", "draft_in_catalan").compact.none? { it.gsub(ours, "x").match? LINK }
  end
end
