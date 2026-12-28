class Gestio::StripeComparisonsController < Gestio::BaseController
  # Stripe is asked only once somebody has chosen the days.
  def show
    asked = params[:from] || params[:to]
    @from, @to = asked ? params.values_at(:from, :to).map { ActiveModel::Type::Date.new.cast it.to_s } : [Date.current.beginning_of_month, Date.current]
    return unless asked

    comparison = StripeComparison.new(@from, @to)
    return @refusal = t(".days") unless comparison.askable?

    comparison.differences
    @comparison = comparison
  rescue ApplicationGateway::Unavailable
    @refusal = t(".silent")
  rescue ApplicationGateway::Refused => error
    @refusal = t(".refused", reason: error.message)
  end
end
