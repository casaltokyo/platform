# The contact form while the inbox is off. An answer to this mail goes to whoever wrote the form.
class ContactMessageMailer < ApplicationMailer
  BOARD = "info@casal.tokyo"

  def to_board(contact_message)
    @contact_message = contact_message
    I18n.with_locale(:ca) { mail to: BOARD, reply_to: contact_message.email_address, subject: contact_message.subject || t("gestio.contact_message_mailer.to_board.subject") }
  end
end
