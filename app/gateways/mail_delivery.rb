# What Action Mailer hands each message to.
class MailDelivery
  def initialize(settings)
    @part = settings[:part]
  end

  def deliver!(mail) = PostmarkGateway.current(part: @part).deliver(mail)
end
