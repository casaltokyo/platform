require "application_system_test_case"
require "support/sample_lesson_packs"

class ClassesOnAPhoneTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper
  include SampleLessonPacks

  setup do
    LegalText.write_missing
    page.current_window.resize_to 390, 844
  end

  teardown { page.current_window.resize_to 1400, 1400 }

  test "from the form in the page to a lesson that the teacher marks" do
    visit "/qui-som"
    scroll_to find("turbo-frame#class_request")
    within "turbo-frame#class_request" do
      fill_in "Nom", with: "Nora"
      fill_in "Cognom(s)", with: "Prova"
      fill_in "Correu electrònic", with: "nora@example.com"
      select "Particular", from: "Quina classe vols fer"
      select "A2", from: "Nivell de català"
      fill_in "Quins dies i hores et van bé", with: "Dimarts a la tarda"
      find("#consent").check
      click_on "Envia"
      assert_selector "h2", text: "Hem rebut la teva petició"
    end

    sign_in members(:anna)
    carry_out_all
    visit gestio_conversations_path
    click_on "Petició de classes de català"
    click_on "Prepara-li un paquet de classes"
    select "Paquet de 5 classes particulars, 5 classes, 20.000 ¥", from: "Paquet"
    assert_selector "option[selected]", text: "Nora Prova", visible: :all
    select "Roger Prova", from: "Professor"
    click_on "Fes el paquet"
    assert_text "Paquet fet."
    carry_out_all

    visit URI(mails.last.text_part.body.decoded[%r{https?://\S+el-meu-paquet\S+}]).request_uri
    find("#consent").check
    click_on "Continua cap al pagament"
    assert_selector "h1", text: "Pagament"
    find("#card-number input").set "4242 4242 4242 4242"
    find("button[value=card]:enabled").click
    assert_selector "h1", text: "S'està comprovant el pagament"
    stripe_says "payment_intent.succeeded", Payment.sole
    assert_selector "h1", text: "Les teves classes", wait: 10
    assert_text "Queden 5 classes de 5"

    visit lessons_path(secret: teacher_link.secret)
    click_on "Apunta una classe de Nora Prova"
    assert_text "Classe apuntada. A Nora Prova li queden 4 classes."
    find("summary", text: "Classes apuntades").click
    click_on "Desfés"
    assert_text "Classe desfeta. A Nora Prova li queden 5 classes."

    visit gestio_lesson_pack_path(LessonPack.newest_first.first)
    click_on "Acaba el paquet abans d'hora"
    choose "L'alumne ho deixa"
    accept_confirm { click_on "Acaba el paquet" }
    assert_text "Paquet acabat."
    assert_selector "dd", text: "20.000 ¥"
    assert evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth")
  end
end
