# What people wrote in the contact form of the old site. Each message is a closed conversation, unless nobody had
# opened it there: then the Casal still owes an answer. Nobody is told and nobody becomes responsible.
#
# The names of the fields are those that the form got when it was made. One that is not recognised stops the import,
# until form_fields.tsv says what it is: name, family_name, email, message, or none.
class Wix::Private::Messages < Wix::Private::Step
  MEANINGS = {"email" => /e-?mail|correu|メール/i, "family_name" => /last.?name|cognom|surname|姓/i, "name" => /first.?name|\Anom|\Aname|名前/i, "message" => /missatge|message|long.?answer|メッセージ/i}
  # A form with these is not the one to write to the Casal, and what it holds stays there.
  NOT_WANTED = /birth|naixement|address|adre[cç]a|生年月日|住所/i
  # Conversations older than this are deleted here each night.
  KEPT_FOR = Conversation::KEPT_FOR

  def bring(submissions, fields:, people:)
    @fields, @people = fields, people
    each_numbered(submissions, "Message") { |submission| bring_submission submission }
  end

  private

  def bring_submission(submission)
    answers = submission.fetch("submissions")
    return @counts[:forms_out_personal] += 1 if answers.keys.any? { !@fields.key?(it) && it.match?(NOT_WANTED) && !it.match?(MEANINGS["email"]) }

    said = answers.each_with_object(Hash.new { |all, meaning| all[meaning] = [] }) { |(field, value), all| all[meaning_of(field)] << value.to_s if value.present? }
    # The one of the newsletter asks only for the address, and the list of the readers has it.
    return @counts[:forms_out_without_message] += 1 if said["message"].empty?
    return @counts[:messages_out_too_old] += 1 if Time.zone.parse(submission.fetch("createdDate")).before?(KEPT_FOR.ago)

    known = row(:message, submission.fetch("id"))
    return @counts[known.deleted? ? :messages_deleted_here : :messages_same] += 1 if known

    address = email_in(said["email"].first) or raise Stopped, "There is a message without an address to answer to"
    return @counts[:messages_deleted_here] += 1 if @people.gone?(addresses: [address])

    keep :message, submission.fetch("id"), conversation(submission, said, address)
    @counts[submission["seen"] ? :messages_closed : :messages_open] += 1
  end

  def meaning_of(field)
    @fields[field] || MEANINGS.find { |_, words| field.match? words }&.first || raise(Stopped, "The forms have a field #{field}, and form_fields.tsv has to say what it is")
  end

  def conversation(submission, said, address)
    at, contact = Time.zone.parse(submission.fetch("createdDate")), @people.known_by([address])
    state = submission["seen"] ? {state: "no_answer", settled_at: at} : {state: "waiting", late_from: WorkingTime.after(Time.current, Conversation::LATE_AFTER)}
    conversation = Conversation.create!(contact:, email_address: address, name: full_name(said["name"].first, said["family_name"].first), language: contact&.language,
      last_message_at: at, created_at: at, test_data: @test_data, **state)
    conversation.messages.create!(kind: "received", body: said["message"].join("\n\n"), created_at: at)
    conversation
  end
end
