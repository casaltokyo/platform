# A block of the newsletter that shows a record of ours, with a few sentences. All but the sentences come from the
# record each time. The block says why the record cannot be there now, with refusal, and which text it takes the
# sentences from, with text_shown.
module Block::Card
  extend ActiveSupport::Concern

  LONGEST = 600

  included do
    self.worded = %i[sentences]

    # Not in a draft: the assistant may write more, and a member shortens it there.
    validates :sentences, length: {maximum: LONGEST}, on: :publication, unless: :left_out?
    validate -> { errors.add self.class::FIELDS.first, refusal_in_words if refusal }, on: :publication, unless: :left_out?
  end

  def checked? = true

  def refusal_in_words = refusal&.then { I18n.t(it, scope: "gestio.blocks.#{kind}.refusals", locale: :ca) }

  def nothing_to_show? = refusal.present?

  def sentences_to_show = sentences || text_shown.first_sentences(3)
end
