require "test_helper"

class MembersTest < ActionDispatch::IntegrationTest
  setup { sign_in members(:anna) }

  test "the board sees its members and who added them" do
    get gestio_members_path

    assert_select "li h2", 2
    assert_select "##{dom_id members(:bernat)}", /bernat@example.com.*per Anna Prova/m
    assert_select "##{dom_id members(:anna)}", /des del servidor.*Ets tu/m
    assert_select "##{dom_id members(:anna)} form", 0
  end

  test "a member adds another one" do
    post gestio_members_path, params: {member: {name: "Dolors Prova", email_address: "dolors@example.com"}}

    follow_redirect!
    assert_select "[role=status]", "Dolors Prova ja pot entrar."
    assert_equal members(:anna), Identity.find_by!(email_address: "dolors@example.com").member.added_by
  end

  test "an address that is a member's already is refused, and what was typed stays" do
    post gestio_members_path, params: {member: {name: "Bernat", email_address: "bernat@example.com"}}

    assert_response :unprocessable_content
    assert_select "[role=alert] li", "L'adreça electrònica no està disponible"
    assert_select "input[name='member[name]'][value=Bernat]"
    assert_equal 2, Member.count
  end

  test "a removal is at once, and the page says who did it" do
    delete gestio_member_path(members(:bernat))

    follow_redirect!
    assert_select "[role=status]", "Bernat Prova ja no pot entrar a l'espai de gestió."
    assert_select "##{dom_id members(:bernat)}", /Baixa: .*per Anna Prova/m
    assert_nil identities(:bernat).reload.member
  end

  test "nobody removes themselves" do
    delete gestio_member_path(members(:anna))

    follow_redirect!
    assert_select "[role=alert]"
    assert_equal 2, Member.current.count
  end

  private

  def dom_id(...) = ActionView::RecordIdentifier.dom_id(...)
end
