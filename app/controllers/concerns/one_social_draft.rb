# For the controllers of one draft. Each is in a frame of its own, so what somebody is writing in another one stays.
module OneSocialDraft
  extend ActiveSupport::Concern

  included do
    before_action :find_draft
  end

  private

  def find_draft = @draft = SocialDraft.find(params[:social_draft_id] || params[:id])

  # The block runs in the same transaction, when the text is saved.
  def save_text(&)
    typed = params.expect(social_draft: %i[text written_from])
    @draft.save_settings(SocialDraft.typed(typed[:text], mark: typed[:written_from]), read: params[:settings_read], by: Current.member, &)
  end

  def show_draft(alert: nil)
    redirect_to gestio_social_draft_path(@draft), status: :see_other, alert:
  end

  def show_refusal = render("gestio/social_drafts/show", status: :unprocessable_content)
end
