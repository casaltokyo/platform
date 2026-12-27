class MailJob < ActionMailer::MailDeliveryJob
  include LeavesIncident
end
