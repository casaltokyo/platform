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

  # What the texts are, :public or :private, which decides who gets them: see OpenRouterGateway.
  class_attribute :kind

  # The part it works for, or nil for none.
  class_attribute :part

  # The names of what it is given. files are the ones that are an attached file.
  class_attribute :fields, default: []
  class_attribute :files, default: []

  class_attribute :structure

  # In tokens, of which a Japanese page takes about 4,000. What the model thinks counts too.
  class_attribute :longest_answer, default: 8_000

  def self.purpose = name.demodulize.underscore

  def initialize(given)
    raise ArgumentError, "#{self.class.name} takes #{(fields + files).to_sentence}, not #{given.keys.to_sentence}" if given.keys.sort != (fields + files).sort

    # A task that does not say what its texts are must not get as far as a row.
    OpenRouterGateway::KINDS.fetch kind
    @fields = Assistant.check_plain(given.slice(*fields))
    @files = given.slice(*files)
  end

  # Another one when anything that is sent changes.
  def version = Digest::SHA256.hexdigest([@fields, checksums].to_json)

  # What is kept of the question. A file stays where it is.
  def sent = {fields: question, files: checksums}

  # Every call is counted, also one that ends without an answer.
  def ask(part: self.part)
    answer = OpenRouterGateway.current(part:).ask(kind:, name: self.class.purpose, instructions:, fields: question, documents:, structure:, longest_answer:) do |usage|
      AssistantCall.count_in self, usage
    end
    raise ApplicationGateway::Refused.because(:ai_wrong_structure) unless complete?(answer.content)

    answer
  end

  private

  # What a task adds to its fields, such as the words of the glossary.
  def question = @fields

  # For what the structure cannot say.
  def complete?(answer) = true

  # A file that was taken away since is a change like any other.
  def checksums = @files.transform_values { it.checksum if it.attached? }

  def documents
    raise ApplicationGateway::Refused.because(:ai_no_file) unless @files.values.all?(&:attached?)
    @files.values.map { Assistant::Document.new it }
  end

  def instructions = [self.class.purpose, "every_task"].map { INSTRUCTIONS.join("#{it}.md").read }.join("\n")
end
