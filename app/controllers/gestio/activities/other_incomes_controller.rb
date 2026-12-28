class Gestio::Activities::OtherIncomesController < Gestio::BaseController
  include OneActivity

  before_action -> { @income = Activity::Income.new(@activity) }, only: %i[index create]

  def index
    @other_income = OtherIncome.new(received_on: [@activity.starts_at.to_date, Date.current].min)
  end

  def create
    @other_income = OtherIncome.new(activity: @activity, added_by: Current.member, **params.expect(other_income: %i[amount description received_on way]))
    return render(:index, status: :unprocessable_content) unless @other_income.save

    redirect_to gestio_activity_other_incomes_path(@activity), status: :see_other, notice: t(".done", amount: helpers.yens(@other_income.amount))
  end

  def destroy
    @activity.other_incomes.find(params[:id]).destroy!
    redirect_to gestio_activity_other_incomes_path(@activity), status: :see_other, notice: t(".done")
  end
end
