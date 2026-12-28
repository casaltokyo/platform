class Gestio::SocialDrafts::PostingsController < Gestio::BaseController
  include OneSocialDraft

  # With the text that is on the screen, saved or not: that is the one that was copied.
  def create
    return show_draft if @draft.posted?

    saved = save_text { @draft.mark_posted(text: params.dig(:social_draft, :text), photo_id: params[:photo_id].presence, by: Current.member) }
    saved ? show_draft : show_refusal
  end

  def destroy
    @draft.unmark_posted
    show_draft
  end
end
