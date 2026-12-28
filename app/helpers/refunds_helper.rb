module RefundsHelper
  def refund_in_words(refund)
    state = if refund.refunded_at then done_in_words(refund)
    elsif refund.by_hand? then "by_hand"
    elsif refund.at_square? then "at_square"
    elsif refund.failed? then "failed"
    else "on_its_way"
    end
    t state, scope: "gestio.refunds.states", way: refund.payment&.then { t(it.way, scope: "gestio.payments.ways") }, time: refund.refunded_at&.then { l(it.to_date, format: :short) }
  end

  private

  # One that has outlived its payment does not know how that was made.
  def done_in_words(refund)
    return "done_by_hand" if refund.by_hand?

    refund.payment ? "done" : "done_in_past_year"
  end
end
