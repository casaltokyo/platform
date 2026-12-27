class Fake::PostmarkGateway < PostmarkGateway
  include Fake::Recorder

  private

  def post(mail)
    record :deliver, mail: mail
    # Where Rails' own assertions about mail look.
    ActionMailer::Base.deliveries << mail
    SecureRandom.uuid
  end
end
