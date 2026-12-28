# One thing the AI is asked to do. A part writes a class here, and its instructions in English in
# config/assistant/<purpose>.md:
#
#   class Assistant::MessageSorting < Assistant::Task
#     self.kind = :private
#     self.part = :inbox
#     self.fields = %i[subject text]
#     self.structure = Assistant::Structure.new(urgent: {type: "boolean", description: "..."})
#   end
class Assistant::Task
  INSTRUCTIONS = Rails.root.join("config/assistant")

  # What the texts are, :public or :private, which decides who gets them: see OpenRouterGateway. The record
  # they are of can say another one: see HasProposals#kind_for.
  class_attribute :kind

  # The part it works for, or nil for none.
  class_attribute :part

  # The names of what it is given. files are the ones that are an attached file.
  class_attribute :fields, default: []
  class_attribute :files, default: []

  class_attribute :structure

  # In tokens. What the model thinks counts too.
  class_attribute :longest_answer, default: 8_000

  def self.purpose = name.demodulize.underscore

  def initialize(given, kind = self.class.kind)
    raise ArgumentError, "#{self.class.name} takes #{(fields + files).to_sentence}, not #{given.keys.to_sentence}" if given.keys.sort != (fields + files).sort

    # A task that does not say what its texts are must not get as far as a row.
    OpenRouterGateway::KINDS.fetch kind
    self.kind = kind
    Assistant.check_nobody_was_read
    @fields = Assistant.check_plain(given.slice(*fields))
    @files = given.slice(*files)
  end

  # Another one when what the record says changes. A change in the glossary does not make an answer outdated.
  def version = Digest::SHA256.hexdigest([@fields, checksums].to_json)

  # What is kept of the question. A file stays where it is.
  def sent = {fields: whole_question, files: checksums}

  # The block gets the AssistantCall, also of a call that cost money and ends without an answer.
  def ask(part: self.part)
    answer = OpenRouterGateway.current(part:).ask(kind:, name: self.class.purpose, instructions:, fields: whole_question, documents:, structure:, longest_answer:) do |usage|
      AssistantCall.count_in(self, usage).then { |call| yield call if block_given? }
    end
    wrong = wrong_with(answer.content)
    raise ApplicationGateway::Refused.because(wrong) if wrong

    answer
  end

  private

  # A task overrides it to send its fields in another shape, or with words of the glossary.
  def question = @fields

  # Once, so that what is kept is what was sent: somebody can change the glossary in between.
  def whole_question = @_whole_question ||= question

  # For what the structure cannot say: the name of the sentence that says it, in gestio.refusals.
  def wrong_with(answer) = nil

  def checksums = @files.transform_values { it.checksum if it.attached? }

  def documents
    raise ApplicationGateway::Refused.because(:ai_no_file) unless @files.values.all?(&:attached?)
    @files.values.map { Assistant::Document.new it }
  end

  def instructions = [self.class.purpose, "every_task"].map { INSTRUCTIONS.join("#{it}.md").read }.join("\n")
end
