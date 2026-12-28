class Gestio::TermsController < Gestio::BaseController
  before_action -> { @term = Term.find(params[:id]) }, only: %i[show update destroy]

  def index
    @term = Term.new(year: Date.current.year)
    show_list
  end

  def create
    @term = Term.new(term_params)
    return show_list(status: :unprocessable_content) unless @term.save

    redirect_to gestio_term_path(@term), status: :see_other
  end

  def show
    show_term
  end

  def update
    return show_term(status: :unprocessable_content) unless @term.save_settings(term_params, read: params[:settings_read], by: Current.member)

    redirect_to gestio_term_path(@term), status: :see_other, notice: t(".saved")
  end

  def destroy
    if @term.destroy
      redirect_to gestio_terms_path, status: :see_other, notice: t(".deleted", name: @term.name)
    else
      redirect_to gestio_term_path(@term), status: :see_other, alert: t(".has_sessions")
    end
  end

  private

  def show_list(**)
    @terms = Term.newest_first
    @sessions = Activity.of_terms.group(:term_id).count
    render(:index, **)
  end

  def show_term(**)
    @new_session = Term::NewSession.for(@term)
    render(:show, **)
  end

  def term_params = params.expect(term: %i[poster_id season year])
end
