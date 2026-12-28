class Gestio::Conversations::ResponsibilitiesController < Gestio::BaseController
  include OneConversation

  def update
    member = Member.current.find(params.expect(:member_id))
    @conversation.assign member
    back t((member == Current.member) ? ".yours" : ".given", name: member.name)
  end
end
