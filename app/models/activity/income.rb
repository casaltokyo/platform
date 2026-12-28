# What an activity has brought in: what people paid for it, without what went back, and what a member typed in.
class Activity::Income
  # What people pay for an activity. Each of these has an activity_id.
  PAID_FOR = [Booking, Donation, LessonPack]

  attr_reader :activity, :others

  class << self
    # By activity, with the same few queries for one and for a whole year.
    def of(activities)
      others = others_of(activities).group_by(&:activity_id)
      payments = payments_of(activities).group_by { it.payable.activity_id }
      activities.index_with { new(it, payments: payments[it.id].to_a, others: others[it.id].to_a) }
    end

    def others_of(activities) = OtherIncome.where(activity: activities).latest_first.includes(:added_by)

    def payments_of(activities)
      PAID_FOR.map { |model| Payment.money_succeeded.where(payable_type: model.name, payable_id: model.where(activity: activities).select(:id)) }
        .reduce(:or).includes(:fee, :payable, :refunds)
    end
  end

  def initialize(activity, payments: self.class.payments_of(activity).to_a, others: self.class.others_of(activity).to_a)
    @activity = activity
    @payments = payments
    @others = others
  end

  def of_sign_ups = paid_for(Booking).sum(&:left)
  # A part of those: who cancelled is not in the guest list any more.
  def of_cancelled = paid_for(Booking).select { it.payable.over? }.sum(&:left)
  def of_lesson_packs = paid_for(LessonPack).sum(&:left)
  def of_donations = paid_for(Donation).sum(&:left)
  def of_participants = of_sign_ups + of_lesson_packs
  def of_others = others.sum(&:amount)
  # What nobody paid to take part.
  def of_the_rest = of_donations + of_others
  def total = of_participants + of_the_rest

  # What Stripe kept, also of what went back later: it returns no fee.
  def fees = @payments.sum { it.fee&.amount.to_i }
  def fees_to_come = @payments.count { it.fee && it.fee.amount.nil? }

  # By the way that it came, without those that brought nothing.
  def by_way
    sums = (@payments.map { [it.way, it.left] } + others.map { [it.way, it.amount] }).group_by(&:first).transform_values { |rows| rows.sum(&:last) }
    sums.reject { |_, amount| amount.zero? }.sort.to_h
  end

  def grant_year = activity.counted_in

  private

  def paid_for(model) = @payments.select { it.payable.is_a? model }
end
