class ApplicationMailer < ActionMailer::Base
  include LanguageOfAddress::InLinks

  # The part whose mail this is. While it is off, its mail does not leave.
  class_attribute :part, instance_accessor: false

  add_delivery_method :postmark, MailDelivery
  self.delivery_method = :postmark
  self.delivery_job = MailJob

  default from: "info@casal.tokyo", delivery_method_options: -> { {part: self.class.part} }
  layout "mailer"

  # The address of a public file has no host in a page, and needs one in a mail.
  around_action ->(_, action) { ActiveStorage::Current.set(url_options: self.class.default_url_options, &action) }
end
