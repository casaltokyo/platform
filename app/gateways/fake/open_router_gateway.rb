# Answers what was prepared for the task, or something invented that fits:
#
#   Fake::OpenRouterGateway.answers["receipt_reading"] = {supplier: "Botiga de prova", ...}
#   Fake::OpenRouterGateway.answers["receipt_reading"] = ->(fields) { ... }
class Fake::OpenRouterGateway < OpenRouterGateway
  include Fake::Recorder

  INVENTED = {
    "manual_draft" => {
      notes: "El parc tanca a les cinc.",
      tasks: [{name: "Reservar el parc", days_before: 60, role: "", details: "Per telèfon."}, {name: "Comprar castanyes", days_before: 7, role: "Voluntaris", details: ""}],
      budget: [{name: "Parc", price: 8_000, quantity: 1, note: ""}],
      shopping: [{name: "Castanyes", quantity: 6, unit: "kg", people: 40, note: ""}],
      suppliers: [{name: "Fruiteria de prova", supplies: "Castanyes", phone: "03-0000-0000", email_address: "", link: "https://example.com", note: ""}],
      mails: []
    },
    "message_reading" => {topic: "other", needs_answer: true, urgent: false, summary: "Un missatge de prova", draft: "Bon dia,\n\n[resposta de prova]\n\nCasal Català Tokyo", draft_in_catalan: nil},
    "receipt_reading" => {supplier: "Botiga de prova", registration_number: "T1234567890123", number: "R-0042", date: "2026-10-02", currency: "JPY", total: 1_100, tax: 100, bought: "Gots i plats de paper", category: "material", several_receipts: false},
    "social_text" => ->(fields) { {text: "[#{fields["write_in"]}] #{fields.values_at("title", "date", "place").compact.join("\n")}"} },
    "translation" => ->(fields) { {texts: fields["texts"].map { |text| {name: text["name"], text: text["text"].to_s.sub(/\A(?:<[^>]+>)*(?=.)/) { "#{it}[#{fields["translate_into"]}] " }} }} }
  }

  class_attribute :answers, default: INVENTED.dup

  def self.reset
    super
    self.answers = INVENTED.dup
  end

  private

  def kept_nowhere
    raise self.class.failure if self.class.failure

    [{model_id: KINDS[:private][:model], tag: "google-vertex/global", safety_retention: false}]
  end

  def post(question)
    record(:ask, question:)
    answer = answers.fetch(question.dig(:response_format, :json_schema, :name))
    answer = answer.call(JSON.parse(question[:messages].last[:content].last[:text])) if answer.respond_to? :call
    {model: question[:model], provider: "Prova", choices: [{finish_reason: "stop", message: {content: answer.to_json}}], usage: {prompt_tokens: 1_000, completion_tokens: 500, cost: 0.01}}
  end
end
