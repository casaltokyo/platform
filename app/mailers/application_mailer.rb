class ApplicationMailer < ActionMailer::Base
  include LanguageOfAddress::InLinks

  # The part whose mail this is. While it is off, its mail does not leave.
  class_attribute :part, instance_accessor: false

  add_delivery_method :postmark, MailDelivery
  self.delivery_method = :postmark
  self.delivery_job = MailJob

  default from: "info@casal.tokyo", delivery_method_options: -> { {part: self.class.part} }
  layout "mailer"
end
