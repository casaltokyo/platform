class Gestio::Terms::SessionsController < Gestio::BaseController
  # The texts come next, so it leads to their editor.
  def create
    @term = Term.find(params[:term_id])
    @new_session = Term::NewSession.new(term: @term, **params.expect(session: %i[ends_at price starts_at title]))
    return render("gestio/terms/show", status: :unprocessable_content) unless @new_session.save(by: Current.member)

    redirect_to gestio_activity_text_path(@new_session.activity, "ca"), status: :see_other
  end
end
