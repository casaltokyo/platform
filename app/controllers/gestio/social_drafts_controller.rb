class Gestio::SocialDraftsController < Gestio::BaseController
  include OneSocialDraft

  def show
  end

  def update
    save_text ? show_draft : show_refusal
  end
end
