class Gestio::ShortAddressesController < Gestio::BaseController
  include RecordWithTexts

  def create
    if @record.add_short_address(params.expect(:short_path))
      redirect_to editor_path, status: :see_other, notice: t(".added")
    else
      @short_path = params[:short_path]
      render "gestio/texts/settings", status: :unprocessable_content
    end
  end

  def destroy
    @record.addresses.short.find(params[:id]).destroy!
    redirect_to editor_path, status: :see_other, notice: t(".removed")
  end
end
