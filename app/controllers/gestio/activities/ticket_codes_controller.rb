class Gestio::Activities::TicketCodesController < Gestio::BaseController
  include OneActivity

  def index
    @ticket_code = TicketCode.new(price: 0, uses: 1)
    show_list
  end

  def create
    @ticket_code = TicketCode.new(activity: @activity, added_by: Current.member, **params.expect(ticket_code: %i[code note price uses]))
    return show_list(status: :unprocessable_content) unless @ticket_code.save

    redirect_to gestio_activity_ticket_codes_path(@activity), status: :see_other, notice: t(".done", code: @ticket_code.code)
  end

  # The row stays: it says what those who have used it pay.
  def destroy
    code = @activity.ticket_codes.find(params[:id])
    code.withdraw
    redirect_to gestio_activity_ticket_codes_path(@activity), status: :see_other, notice: t(".done", code: code.code)
  end

  private

  def show_list(**)
    @ticket_codes = @activity.ticket_codes.newest_first.to_a
    @used = TicketCode.uses_of(@ticket_codes)
    render(:index, **)
  end
end
