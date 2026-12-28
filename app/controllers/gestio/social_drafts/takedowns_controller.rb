class Gestio::SocialDrafts::TakedownsController < Gestio::BaseController
  include OneSocialDraft

  def create
    @draft.take_down(by: Current.member)
    show_draft
  end
end
