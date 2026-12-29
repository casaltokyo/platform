# The one door to the models of the AI. OpenRouter passes each request on to a company that runs the
# model, and what the text is decides which model and which companies may get it.
class OpenRouterGateway < ApplicationGateway
  ADDRESS = URI("https://openrouter.ai/api/v1/chat/completions")
  # Those that keep nothing, which anybody can read.
  KEEP_NOTHING = URI("https://openrouter.ai/api/v1/endpoints/zdr")

  # Without data_collection, companies that train on what they get could be chosen. Without
  # require_parameters, one that ignores the structure of the answer.
  ALWAYS = {data_collection: "deny", require_parameters: true}

  # For private texts, a company that keeps neither the question nor the answer. zdr follows the account
  # on OpenRouter, which has to say "ZDR only": otherwise it also lets in those that keep texts to look
  # for abuse. docs/parts/assistant.md lists what else the account must not have on.
  KINDS = {
    private: {model: "anthropic/claude-sonnet-5.6", provider: {**ALWAYS, only: ["google-vertex"], zdr: true}},
    public: {model: "anthropic/claude-opus-5.6", provider: ALWAYS}
  }

  # For the whole call: a limit on the silence would start again with every byte that arrives. The row
  # that waits for the answer loses its claim after Claimable::ABANDONED_AFTER.
  LONGEST_WAIT = 5.minutes

  # The limits that the account or the key sets for a time. The credit is still there.
  SPENT = %w[openrouter_guardrail_budget openrouter_key_limit openrouter_workspace_budget]
  DECLINED = %w[content_policy_violation refusal]

  self.keys = %i[openrouter_api_key]
  self.longest_silence = nil

  Usage = Data.define(:model, :provider, :input_tokens, :output_tokens, :cost)
  Answer = Data.define(:content, :model, :provider)

  # kind is what the text is, :public or :private. fields are plain values by name, and documents are
  # each an Assistant::Document. longest_answer is in tokens, and what the model thinks counts too.
  # The block gets the Usage, also of a call that ends without an answer: it can cost money too.
  def ask(kind:, name:, instructions:, fields:, documents:, structure:, longest_answer:, &)
    Assistant.check_nobody_was_read
    Assistant.check_plain fields
    pdf = documents.any?(&:pdf?)

    read post({
      **KINDS.fetch(kind),
      # Without a limit OpenRouter sets credit aside for the longest answer there is, and refuses calls
      # while credit is left.
      max_tokens: longest_answer,
      reasoning: {effort: "medium", exclude: true},
      messages: [{role: "system", content: instructions}, {role: "user", content: [*documents.map(&:to_part), {type: "text", text: JSON.pretty_generate(fields)}]}],
      response_format: {type: "json_schema", json_schema: {name:, strict: true, schema: structure.schema}},
      # The other readers of PDF files belong to companies that promise nothing about what they keep.
      plugins: ([{id: "file-parser", pdf: {engine: "native"}}] if pdf)
    }.compact), structure, &
  end

  # Whether the company that gets the private texts is still among those that keep nothing, not even to look for abuse.
  def keeps_nothing?
    model, companies = KINDS[:private].then { [it[:model], it[:provider][:only]] }
    offers = kept_nowhere.select { |offer| offer[:model_id] == model && companies.include?(offer[:tag].split("/").first) }
    offers.any? && offers.all? { it[:safety_retention] == false }
  end

  private

  def kept_nowhere
    Timeout.timeout(1.minute) { parse exchange(Net::HTTP::Get.new(KEEP_NOTHING)).body }&.dig(:data) || raise(Unavailable.because(:ai_unavailable, code: 200))
  rescue Timeout::Error
    raise Unavailable.because(:ai_timeout), cause: nil
  end

  def post(question)
    request = Net::HTTP::Post.new(ADDRESS, "Authorization" => "Bearer #{ServiceKeys[:openrouter_api_key]}", "Content-Type" => "application/json")
    request.body = question.to_json
    Timeout.timeout(LONGEST_WAIT) { parse exchange(request).body } || raise(Unavailable.because(:ai_unavailable, code: 200))
  # The company can still finish the answer and charge for it, so a member decides whether to ask again.
  rescue Timeout::Error
    raise Refused.because(:ai_timeout), cause: nil
  end

  def parse(body)
    parsed = JSON.parse(body, symbolize_names: true)
    parsed if parsed.is_a? Hash
  rescue JSON::ParserError
    nil
  end

  # A company that fails after OpenRouter has accepted the request leaves its error in a 200.
  def read(body, structure)
    yield usage_in(body) if body[:usage] && block_given?

    error = body[:error] || body.dig(:choices, 0, :error)
    raise failure_for(error) if error

    choice = body.dig(:choices, 0) || {}
    content = parse(choice.dig(:message, :content).to_s)

    case choice[:finish_reason]
    when "content_filter" then raise Refused.because(:ai_declined)
    when "error" then raise Unavailable.because(:ai_unavailable, code: 200)
    when "length" then raise Refused.because(:ai_cut_short)
    end
    raise Refused.because(:ai_wrong_structure) unless choice[:finish_reason] == "stop" && structure.fits?(content)

    Answer.new content:, model: body[:model], provider: body[:provider]
  end

  # A number that is missing counts as zero: an error here would throw away an answer that is paid.
  def usage_in(body)
    input_tokens, output_tokens, cost = body[:usage].values_at(:prompt_tokens, :completion_tokens, :cost)
    Usage.new(model: body[:model], provider: body[:provider], input_tokens: input_tokens.to_i, output_tokens: output_tokens.to_i, cost: cost.to_d)
  end

  def failure_to_reach(_host, error)
    error.is_a?(Timeout::Error) ? Unavailable.because(:ai_timeout) : Unavailable.because(:ai_unavailable, code: error.class)
  end

  def failure_in(response, _host) = failure_for(parse(response.body.to_s)&.dig(:error), code: response.code.to_i, wait: response["Retry-After"])

  # The message, and most of what comes with it, can quote the text that was sent. Only the code and the
  # names that OpenRouter gives to its errors leave this method.
  def failure_for(error, code: nil, wait: nil)
    # Not a page of a proxy in front of OpenRouter, nor the error of a company that had accepted the request.
    from_openrouter = code && error.is_a?(Hash)
    error = {} unless error.is_a?(Hash)
    code ||= error[:code].to_i
    metadata = error[:metadata] || {}
    source, type = metadata.values_at(:limit_source, :error_type).map { it.to_s[/\A[a-z_]+\z/] }

    if source.in?(SPENT)
      Refused.because(:ai_month_spent)
    elsif source == "openrouter_in_flight_budget"
      Unavailable.because(:ai_unavailable, code:)
    elsif code == 402
      Refused.because(:ai_no_credit)
    elsif type.in?(DECLINED) || metadata.key?(:flagged_input)
      Refused.because(:ai_declined)
    elsif type == "max_tokens_exceeded"
      Refused.because(:ai_cut_short)
    elsif code.in?([408, 504])
      Unavailable.because(:ai_timeout)
    # A 503 also says that the company is busy, and then it says so or how long to wait.
    elsif code == 404 || (code == 503 && from_openrouter && type.nil? && wait.nil?)
      Refused.because(:ai_no_service)
    elsif code == 429 || code >= 500 || code.zero?
      Unavailable.because(:ai_unavailable, code:)
    else
      Refused.because(:ai_refused, code: [code, type].compact.join(" "))
    end
  end
end
