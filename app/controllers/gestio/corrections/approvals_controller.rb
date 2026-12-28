class Gestio::Corrections::ApprovalsController < Gestio::BaseController
  NAMED = 5

  def create
    approval = Correction::Approval.new(corrections: params.fetch(:corrections, []), texts: params.fetch(:texts, []), by: Current.member).run
    redirect_to gestio_corrections_path, status: :see_other, notice: t(".done", count: approval.editions.size), alert: what_stays(approval)
  end

  private

  def what_stays(approval)
    names = approval.refused.first(NAMED).map { "«#{helpers.title_in_list(it).truncate(60)}»" }.to_sentence(locale: :ca)
    [(t(".left_out", count: approval.left_out) if approval.left_out.positive?), (t(".refused", names:) if names.present?)].compact.join(" ").presence
  end
end
