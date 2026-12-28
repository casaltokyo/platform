class Fake::PostmarkGateway < PostmarkGateway
  include Fake::Recorder

  class << self
    # The code of the error with which Postmark refuses each of these addresses in a batch.
    def refusals = @_refusals ||= {}

    # Postmark takes the next batches, and its answer does not arrive.
    attr_accessor :loses_answers

    # Its answer says nothing about the last mail of the next batches.
    attr_accessor :omits_an_answer

    # Called once, while Postmark is told that somebody left or came back.
    attr_accessor :meanwhile

    def reset
      super
      @_refusals = @loses_answers = @omits_an_answer = @meanwhile = nil
    end
  end

  def find_batch(id, stream:)
    raise self.class.failure if self.class.failure

    self.class.sent.select { it[:mail]&.metadata.to_h["batch"] == id && it[:mail].message_stream == stream }.to_h { [it[:mail].metadata["delivery"], it[:message_id]] }
  end

  def delivered_outside?(domain)
    raise self.class.failure if self.class.failure

    self.class.sent.any? { |sent| sent[:call] == :deliver && sent[:mail].destinations.any? { !it.end_with? "@#{domain}" } }
  end

  def suppress(address, stream:) = tell(:suppress, address:, stream:)
  def allow(address, stream:) = tell(:allow, address:, stream:)
  def prepare_stream(id, name:, hook:) = record(:prepare_stream, id:, name:, hook:) && ["webhook updated"]

  private

  def tell(call, **details)
    record(call, **details)
    self.class.meanwhile&.call
    self.class.meanwhile = nil
  end

  def post(mail)
    message_id = SecureRandom.uuid
    record(:deliver, mail:, message_id:)
    # Where Rails' own assertions about mail look.
    ActionMailer::Base.deliveries << mail
    message_id
  end

  def post_all(mails)
    answers = mails.map do |mail|
      code = self.class.refusals.fetch(mail.destinations.sole, 0)
      Answer.new(code:, message_id: (post(mail) if code.zero?))
    end
    raise AnswerLost, "Postmark: TimeoutError" if self.class.loses_answers
    self.class.omits_an_answer ? answers[...-1] : answers
  end
end
