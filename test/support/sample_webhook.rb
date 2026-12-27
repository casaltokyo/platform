# Stands for the class that works on the messages of a service. It writes a row, as the real ones do.
class SampleWebhook
  cattr_accessor :failure

  def self.process(event)
    BoardNotice.create! kind: event.data.fetch("text"), subject: event
    raise failure if failure
  end
end
