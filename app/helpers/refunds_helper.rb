module RefundsHelper
  def refund_in_words(refund)
    state = if refund.refunded_at then refund.by_hand? ? "done_by_hand" : "done"
    elsif refund.by_hand? then "by_hand"
    elsif refund.at_square? then "at_square"
    elsif refund.failed? then "failed"
    else "on_its_way"
    end
    t state, scope: "gestio.refunds.states", way: t(refund.payment.way, scope: "gestio.payments.ways"), time: refund.refunded_at&.then { l(it.to_date, format: :short) }
  end
end
