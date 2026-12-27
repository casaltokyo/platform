# Mail about signing in belongs to no part.
class AccessMailer < ApplicationMailer
  helper AccessHelper

  # Nothing leaves for an address that nobody knows, nor when the code would arrive too late to use.
  # While mail does not reach everybody, anybody could fill the incidents of the board by asking with
  # the address of a former member.
  def code(access_code)
    return unless access_code.usable? && PostmarkGateway.reaches?(access_code.identity.email_address)

    @code = access_code.code
    @secret = access_code.secret
    mail to: access_code.identity.email_address, subject: default_i18n_subject(code: @code)
  end

  def passkey_added(passkey)
    @passkey = passkey
    mail to: passkey.identity.email_address
  end
end
