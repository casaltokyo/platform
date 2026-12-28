# What an activity has brought in: what people paid to come, without what went back, and what a member typed in.
class Activity::Income
  attr_reader :activity, :others

  def initialize(activity)
    @activity = activity
    @payments = Payment.money_succeeded.where(payable_type: "Booking", payable_id: activity.bookings.select(:id)).includes(:refunds).to_a
    @others = activity.other_incomes.latest_first.includes(:added_by).to_a
  end

  def of_sign_ups = @payments.sum(&:left)
  def of_others = others.sum(&:amount)
  def total = of_sign_ups + of_others

  # By the way that it came, without those that brought nothing.
  def by_way
    sums = (@payments.map { [it.way, it.left] } + others.map { [it.way, it.amount] }).group_by(&:first).transform_values { |rows| rows.sum(&:last) }
    sums.reject { |_, amount| amount.zero? }.sort.to_h
  end

  def grant_year = activity.grant_year || GrantYear.covering(activity.starts_at.to_date)
end
