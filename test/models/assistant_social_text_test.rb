require "test_helper"

class AssistantSocialTextTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup { @draft = social_drafts(:chestnuts_x_ja) }

  test "it is given what visitors can read, and what fits below the address" do
    ask
    fields = JSON.parse(Fake::OpenRouterGateway.sent.sole.dig(:question, :messages).last[:content].last[:text])

    assert_equal :public, Assistant::SocialText.kind
    assert_equal ["X", "Japanese", "details", "焼き栗の会", "公園ホール"], fields.values_at("network", "write_in", "phase", "title", "place")
    assert_equal 114, fields["longest"]
    assert_operator SocialDraft::NETWORKS["x"].length_of("#{"栗" * fields["longest"]}\n\n#{@draft.activity.page_url("ja")}"), :<=, 280
    assert_not_includes fields.to_s, @draft.activity.page_url("ja")
  end

  test "an answer with an address that the page does not have is refused, and one that has it is not" do
    ask text: "Mira https://example.org/altre"
    assert_equal "failed", @draft.proposal.state
    assert_match(/enllaç/, @draft.proposal.incidents.sole.reason)

    activity = @draft.activity
    activity.save_draft("ja", seen: activity.newest_edition("ja").mark, by: nil, title: "焼き栗の会", blocks: [{kind: "text", body: "<p>https://example.org/altre を見る</p>"}]).publish(by: nil)
    @draft = SocialDraft.find(@draft.id)
    ask text: "詳しくは https://example.org/altre"
    assert_equal "done", @draft.proposal.state
    assert_equal "詳しくは https://example.org/altre\n\n#{activity.page_url("ja")}", @draft.proposed_text
  end

  test "an empty answer is refused" do
    ask text: " "
    assert_equal "failed", @draft.proposal.state
  end

  test "nothing is asked for a text that is posted already" do
    @draft.mark_posted photo_id: nil, by: members(:anna)
    ask
    assert_empty Proposal.all
  end

  private

  def ask(answer = nil)
    Fake::OpenRouterGateway.answers["social_text"] = answer if answer
    perform_enqueued_jobs { @draft.ask_for_proposal by: members(:anna) }
  end
end
