# Our online payments, refunds and fees of some days next to Stripe's own list. Both sides are joined by the identifier
# and not by the time: a refund is asked for one day and can be done weeks later, and each side writes down another day.
class StripeComparison
  # here and at_stripe are yen, or nil on the side that does not have it. record is our row, if there is one.
  Difference = Data.define(:kind, :id, :at, :record, :here, :at_stripe)

  # In days. Somebody waits while Stripe gives page after page.
  LONGEST = 366
  # The two clocks are not the same.
  MARGIN = 1.hour

  attr_reader :from, :to

  # Two dates, or nil for one that nobody typed well.
  def initialize(from, to)
    @from = from
    @to = to
  end

  def askable? = !!(from && to) && (to - from).between?(0, LONGEST - 1)

  def differences
    @_differences ||= [*of_payments, *of_refunds, *of_others].sort_by { [it.at, it.id] }.tap do |found|
      Payable.load_for found.filter_map(&:record).map { it.is_a?(Refund) ? it.payment : it }
    end
  end

  def payment_count = theirs(:payment).size
  def refund_count = theirs(:refund).size

  private

  def period = @_period ||= from.beginning_of_day..to.end_of_day

  # Stripe keeps the money of the test keys apart, and tells only of that of its key.
  def online = Payment.where.not(stripe_id: nil).where(test_data: StripeGateway.test?)

  def ours
    @_ours ||= {payment: online.money_succeeded.where(received_at: period).to_a, refund: Refund.where(by_hand: false, refunded_at: period, payment: online).to_a}
  end

  # Our refunds were asked for after they were written down, however late they were done.
  def movements
    @_movements ||= StripeGateway.current(part: nil).movements([period.begin, *ours[:refund].map(&:created_at)].min - MARGIN, period.end + MARGIN)
  end

  # Those of these days, and those of others that one of our rows of these days is about.
  def theirs(kind)
    (@_theirs ||= {})[kind] ||= begin
      ids = ours[kind].map(&:stripe_id)
      movements.select { it.kind == kind && !it.undone && (period.cover?(it.at) || it.about.in?(ids)) }.index_by(&:about)
    end
  end

  def of_payments
    # The fee is nil until Stripe has told it.
    pairs(:payment, Payment.includes(:fee), ours[:payment]) do |payment, movement|
      [difference(:payment_amount, payment, movement, payment.amount, movement.amount), difference(:fee, payment, movement, payment.fee&.amount, movement.fee)]
    end
  end

  # Stripe takes no fee for a refund, and the accounts count on that.
  def of_refunds
    pairs(:refund, Refund.includes(:payment), ours[:refund] + failed_later) do |refund, movement|
      [difference(:refund_amount, refund, movement, refund.amount, -movement.amount), difference(:fee, refund, movement, 0, movement.fee)]
    end
  end

  # A refund can fail weeks after it was done. Our row must not say then that the money went back.
  def failed_later
    ids = movements.select { it.kind == :refund && it.undone && period.cover?(it.at) }.map(&:about)
    Refund.where(stripe_id: ids, by_hand: false).where.not(refunded_at: nil)
  end

  def pairs(kind, rows, ours)
    known = rows.where(stripe_id: theirs(kind).keys).or(rows.where(id: ours.map(&:id))).index_by(&:stripe_id)
    (theirs(kind).keys | known.keys).flat_map do |id|
      record, movement = known[id], theirs(kind)[id]
      if movement.nil? then Difference.new(kind: :"#{kind}_missing_at_stripe", id:, at: time_of(record), record:, here: record.amount, at_stripe: nil)
      elsif counted_here?(record) then yield(record, movement).compact
      else Difference.new(kind: :"#{kind}_missing_here", id:, at: movement.at, record:, here: nil, at_stripe: movement.amount.abs)
      end
    end
  end

  # What was given back in another way is not a refund of Stripe, and one that we have not noted as done is not counted yet.
  def counted_here?(record) = record.is_a?(Refund) ? record.given_back? && !record.by_hand? : !!record&.money_succeeded?
  def time_of(record) = record.is_a?(Refund) ? record.refunded_at : record.received_at

  def difference(kind, record, movement, here, at_stripe)
    Difference.new(kind:, id: movement.about, at: movement.at, record:, here:, at_stripe:) unless here == at_stripe
  end

  # What Stripe took or gave for something else, such as money that a bank has claimed. The accounts know nothing of it.
  def of_others
    movements.select { it.kind == :other && period.cover?(it.at) }
      .map { Difference.new(kind: :other, id: it.id, at: it.at, record: nil, here: nil, at_stripe: it.amount - it.fee) }
  end
end
