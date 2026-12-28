# The programme of the Patufets, with the newest term first.
class Public::ProgrammesController < Public::BaseController
  def show
    @terms = Term.listed.on_programme(I18n.locale).includes(poster: :web_versions).load
    @sessions = Activity.listed.shown_in(I18n.locale).where(term: @terms).for_programme.group_by(&:term_id)
  end
end
