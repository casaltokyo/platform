class Public::SitemapsController < Public::BaseController
  def show
    @records = RecordWithTexts::KINDS.select(&:on_site?).flat_map { it.listed.includes(:current_address, :live_editions).select(&:visible?) }
  end
end
