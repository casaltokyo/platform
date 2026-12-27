require "test_helper"

class ConsentTest < ActiveSupport::TestCase
  setup { @contact = contacts(:merce) }

  test "a consent keeps the edition of the sentence and of the policy that were on the screen" do
    accept :data_abroad, :confirmation_by_email, language: "ja"

    about_data, by_email = %w[data_abroad confirmation_by_email].map { |purpose| @contact.consents.find { it.sentence.purpose == purpose } }
    assert_equal [editions(:data_abroad_ja), editions(:privacy_ja), "sign_up"], [about_data.edition, about_data.policy_edition, about_data.form]
    assert_equal [editions(:confirmation_by_email_ja), nil], [by_email.edition, by_email.policy_edition]
  end

  test "somebody who accepted is asked only for the rest" do
    accept :data_abroad

    assert_equal %w[confirmation_by_email], missing(:data_abroad, :confirmation_by_email)
    assert_equal %w[confirmation_by_email], missing(:data_abroad, :confirmation_by_email, language: "ja")
    assert_equal %w[data_abroad], missing(:data_abroad, contact: contacts(:jordi))
  end

  test "whoever is not signed in is asked for everything" do
    accept :data_abroad

    assert_equal %w[data_abroad], Consent.missing(:data_abroad).map(&:purpose)
  end

  test "a new privacy policy asks again whoever accepted the old one, and the old one can still be read" do
    accept :data_abroad, :confirmation_by_email
    publish legal_texts(:privacy), "Desem les dades en un altre lloc."

    assert_equal %w[data_abroad], missing(:data_abroad, :confirmation_by_email)
    old = @contact.consents.find { it.sentence.purpose == "data_abroad" }
    assert_not old.current?
    assert old.policy_edition.reload.archived?
    assert_equal "Desem les dades.", old.policy_edition.blocks.sole.words

    accept :data_abroad
    assert_empty missing(:data_abroad)
    assert_equal 2, @contact.consents.count { it.sentence.purpose == "data_abroad" }
  end

  test "a new sentence asks again too, and a new translation does not ask who read the other language" do
    accept :confirmation_by_email, language: "ja"
    publish legal_texts(:confirmation_by_email), "Accepto rebre-la per correu."
    assert_empty missing(:confirmation_by_email)

    publish legal_texts(:confirmation_by_email), "メールで受け取ります。", language: "ja"
    assert_equal %w[confirmation_by_email], missing(:confirmation_by_email)
  end

  test "nothing is kept when one is not accepted, or when its text changed after the form was opened" do
    questions = Consent.missing(:data_abroad, :confirmation_by_email)
    answers = questions.to_h { [it.purpose, it.read] }

    assert_no_difference -> { Consent.count } do
      assert_not Consent.give(@contact, questions, answers: answers.except("data_abroad"), form: "sign_up")
      assert_not Consent.give(@contact, questions, answers: nil, form: "sign_up")
      publish legal_texts(:privacy), "Un altre text."
      assert_not Consent.give(@contact, Consent.missing(:data_abroad, :confirmation_by_email), answers:, form: "sign_up")
    end
  end

  test "nothing is kept when the board publishes another text while the answer is on its way" do
    questions = Consent.missing(:confirmation_by_email, :data_abroad)
    publish legal_texts(:privacy), "Un altre text."

    assert_no_difference -> { Consent.count } do
      assert_not Consent.give(@contact, questions, answers: questions.to_h { [it.purpose, it.read] }, form: "sign_up")
    end
  end

  test "a form shows what visitors would see, without what the board left hidden" do
    text = legal_texts(:data_abroad)
    edition = text.save_draft("ca", seen: text.newest_edition("ca").mark, by: nil, title: "Text", blocks: [{kind: "text", body: "<p>Accepto.</p>"}, {kind: "text", body: "<p>[pendent]</p>", hidden: true}])
    assert edition.publish(by: members(:anna))

    html = Consent.missing(:data_abroad).sole.html
    assert_includes html, "Accepto."
    assert_not_includes html, "pendent"
  end

  test "a form cannot ask for a text that is not published" do
    editions(:data_abroad_ca).withdraw
    editions(:data_abroad_ja).withdraw

    assert_raises(Consent::NotPublished) { Consent.missing(:data_abroad) }
  end

  test "a text that somebody accepted cannot be deleted" do
    accept :data_abroad

    assert_raises(ActiveRecord::InvalidForeignKey) { editions(:privacy_ca).destroy! }
    assert_not legal_texts(:privacy).destroy
  end

  private

  def accept(*purposes, language: "ca")
    questions = Consent.missing(*purposes, language:)
    assert Consent.give(@contact, questions, answers: questions.to_h { [it.purpose, it.read] }, form: "sign_up")
    @contact.consents.reset
  end

  def missing(*, contact: @contact, language: "ca") = Consent.missing(*, contact:, language:).map(&:purpose)

  def publish(text, words, language: "ca")
    edition = text.save_draft(language, seen: text.newest_edition(language).mark, by: members(:anna), title: "Text", blocks: [{kind: "text", body: "<p>#{words}</p>"}])
    assert edition.publish(by: members(:anna))
  end
end
