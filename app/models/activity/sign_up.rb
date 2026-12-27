# Whether people can sign up, worked out from the dates each time.
module Activity::SignUp
  def takes_sign_ups? = kind.sign_up == :always || (kind.sign_up == :if_wanted && needs_sign_up)

  def sign_up_ends_at = sign_up_closes_at || starts_at

  # What its page says: not_needed, closed, not_announced, upcoming or open. Nil once the activity has
  # finished or is cancelled, when there is nothing more to say.
  def sign_up_state
    return if finished? || cancelled?
    return :not_needed unless takes_sign_ups?
    return :closed if sign_up_ends_at <= Time.current
    return :upcoming if sign_up_opens_at&.future?

    (sign_up_opens_at && details?) ? :open : :not_announced
  end
end
