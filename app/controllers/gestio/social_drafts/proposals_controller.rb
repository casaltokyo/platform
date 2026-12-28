class Gestio::SocialDrafts::ProposalsController < Gestio::BaseController
  include OneSocialDraft

  # The page asks here until there is an answer.
  def show
    return head(:no_content) if @draft.proposal_stage == "working"

    render formats: :turbo_stream
  end

  def create
    @draft.ask_for_proposal(by: Current.member)
    answer
  end

  def update
    done = @draft.use(proposal_on_screen, seen: params[:seen], by: Current.member)
    show_draft(alert: (t(".impossible") unless done))
  end

  def destroy
    proposal_on_screen.discard(by: Current.member)
    answer
  end

  private

  # Somebody can have asked again since the page was opened.
  def proposal_on_screen = @draft.proposals.find(params[:proposal])

  # Only what is below the text, which somebody can be writing.
  def answer
    respond_to do |format|
      format.turbo_stream { render :show }
      format.html { show_draft }
    end
  end
end
