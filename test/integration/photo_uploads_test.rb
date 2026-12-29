require "test_helper"
require "support/forgery_protection"
require "support/guarded_forms"
require "support/sent_photos"

class PhotoUploadsTest < ActionDispatch::IntegrationTest
  include ForgeryProtection
  include GuardedForms
  include SentPhotos

  STREAM = {"Accept" => "text/vnd.turbo-stream.html"}

  setup do
    @walk = activities(:walk)
    with_original photos(:path)
  end

  test "a member makes the link of an activity, and cancels it" do
    sign_in members(:anna)
    get gestio_activity_gallery_path(@walk)
    assert_select "#photo-link form[action=?]", gestio_activity_photo_link_path(@walk)
    2.times { post gestio_activity_photo_link_path(@walk) }
    link = @walk.photo_link
    assert_equal 1, @walk.personal_links.count
    assert_in_delta 30.days.from_now, link.expires_at, 1.day
    follow_redirect!
    address = css_select("#photo-link input[readonly]").sole["value"]

    get address
    assert_response :success
    delete gestio_activity_photo_link_path(@walk)
    get address
    assert_response :not_found
  end

  test "somebody without an account says who they are and sends photos, which wait" do
    ["", "/ja"].each do |language|
      secret = @walk.open_photo_link(by: members(:anna)).secret
      get "#{language}/envia-fotos", params: {secret:}
      assert_select "h1"
      post_guarded "#{language}/envia-fotos", {secret:, photo_sender: {name: "Pau Inventat"}, consent: box}
      follow_redirect!
      assert_equal "#{language}/envia-fotos/tria", request.path
      sending = css_select("input[name=secret]").sole["value"]

      assert_difference -> { Photo.held.count }, 1 do
        post "#{language}/envia-fotos/tria", params: {secret: sending, pictures: [file(draw(60, 40)), file(with_ending(".jpg", "%PDF-1.4"))]}, headers: STREAM
      end
      assert_select "turbo-stream[target=sent]", /1/
      assert_select "turbo-stream[target=photos_refused] li", 1

      post "#{language}/envia-fotos/tria", params: {secret: sending, pictures: [file(draw(70, 40))]}
      follow_redirect!
      assert_select "#sent", /2/
    end
    get "/activitats/passejada-2026/fotos"
    assert_select "main li img", 1
  end

  test "without a text that the board publishes there is no form, and the member reads which" do
    secret = @walk.open_photo_link(by: members(:anna)).secret
    get "/envia-fotos", params: {secret:}
    assert_select "form", /acceptes que es publiquin/
    consent = box
    sign_in members(:anna)

    %w[photo_sending data_abroad privacy].each do |purpose|
      texts = LegalText.of(purpose).live_editions.each(&:archived!)
      get "/envia-fotos", params: {secret:}
      assert_select "main form", 0
      assert_select "main a[href^='mailto:']", 1
      post_guarded "/envia-fotos", {secret:, photo_sender: {name: "Pau"}, consent:}
      assert_empty PhotoSender.all

      get gestio_activity_gallery_path(@walk)
      assert_equal [gestio_legal_text_text_path(LegalText.of(purpose), "ja")], css_select("#photo-link p a").map { it["href"] }
      texts.each(&:live!)
    end

    get gestio_activity_gallery_path(@walk)
    assert_select "#photo-link"
    assert_select "#photo-link p a", 0
  end

  test "whoever sends photos accepts that their data go abroad, also when they are signed in and did so before" do
    merce = contacts(:merce)
    Consent.give(merce, asked = Consent.missing(:data_abroad), answer: Consent.read_in(asked), form: "family")
    sign_in merce.identity
    secret = @walk.open_photo_link(by: members(:anna)).secret
    get "/ja/envia-fotos", params: {secret:}

    [nil, "un altre text"].each do |consent|
      post_guarded "/ja/envia-fotos", {secret:, photo_sender: {name: "Pau Inventat"}, consent:}
      assert_response :unprocessable_content
      assert_select "[role=alert]", /#{I18n.t "open.consents.missing", locale: :ja}/
      assert_select "input[value='Pau Inventat']"
    end
    assert_empty PhotoSender.all

    assert_difference -> { Consent.count }, 2 do
      post_guarded "/ja/envia-fotos", {secret:, photo_sender: {name: "Pau Inventat"}, consent: box}
    end
    assert_equal [["photos", editions(:photo_sending_ja), nil, nil], ["photos", editions(:data_abroad_ja), editions(:privacy_ja), nil]],
      PhotoSender.sole.consents.order(:id).map { [it.form, it.edition, it.policy_edition, it.contact] }
  end

  test "nobody sends anything without a name, a person behind it, or a link that is open" do
    link = @walk.open_photo_link(by: members(:anna))
    get "/envia-fotos", params: {secret: link.secret}
    consent = box
    post_guarded "/envia-fotos", {secret: link.secret, photo_sender: {name: " "}, consent:}
    assert_response :unprocessable_content
    assert_select "input[name=secret][value=?]", link.secret
    post_guarded "/envia-fotos", {secret: link.secret, photo_sender: {name: "Pau"}, consent:}, answer: nil
    assert_response :unprocessable_content
    assert_empty PhotoSender.all

    pau = link.photo_senders.create!(name: "Pau")
    get "/envia-fotos/tria", params: {secret: link.secret}
    assert_response :not_found
    link.cancel by: members(:anna)
    post "/envia-fotos/tria", params: {secret: pau.secret, pictures: [file(draw(60, 40))]}
    assert_response :not_found
    get "/envia-fotos", params: {secret: link.secret}
    assert_response :not_found
    assert_empty Photo.held
  end

  test "whoever accepted a text that has changed since is asked again before sending more" do
    secret = @walk.open_photo_link(by: members(:anna)).secret
    %w[privacy photo_sending].each do |purpose|
      get "/envia-fotos", params: {secret:}
      post_guarded "/envia-fotos", {secret:, photo_sender: {name: "Pau Inventat"}, consent: box}
      sending = PhotoSender.order(:id).last.secret
      publish_another purpose

      assert_no_difference -> { Photo.count } do
        post "/envia-fotos/tria", params: {secret: sending, pictures: [file(draw(60, 40))]}
      end
      assert_redirected_to photo_sender_path(secret:)
      get "/envia-fotos/tria", params: {secret: sending}
      follow_redirect!
      assert_select "input[name=consent]"
    end
  end

  test "nobody sends more once the board takes back the sentence about publishing them" do
    secret = @walk.open_photo_link(by: members(:anna)).secret
    get "/envia-fotos", params: {secret:}
    post_guarded "/envia-fotos", {secret:, photo_sender: {name: "Pau Inventat"}, consent: box}
    LegalText.of("photo_sending").live_editions.each(&:withdraw)

    assert_no_difference -> { Photo.count } do
      post "/envia-fotos/tria", params: {secret: PhotoSender.sole.secret, pictures: [file(draw(60, 40))]}
    end
    follow_redirect!
    assert_select "main form", 0
    assert_select "main a[href^='mailto:']", 1
  end

  test "the link of another task does not open the page, and with the part off none does" do
    other = @walk.personal_links.create!(task: "preview", person: "Pau", expires_at: 1.day.from_now, added_by: members(:anna))
    get "/envia-fotos", params: {secret: other.secret}
    assert_response :not_found

    secret = @walk.open_photo_link(by: members(:anna)).secret
    parts(:photo_uploads).switch_off
    get "/envia-fotos", params: {secret:}
    assert_response :not_found
  end

  test "a member sees who sent each photo where they look at it, and the log never does" do
    sign_in members(:anna)
    photo = send_photo
    get gestio_held_album_path(photo.album)
    assert_select "##{ActionView::RecordIdentifier.dom_id photo}", /Pau Inventat/
    get edit_gestio_album_photo_path(photo.album, photo)
    assert_select "main", /Pau Inventat/

    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_not_includes filter.filter({"photo_sender" => {"name" => "Pau"}}).to_s, "Pau"
  end

  private

  # What the box of the page on the screen sends.
  def box = css_select("input[name=consent]").sole["value"]

  def file(path) = Rack::Test::UploadedFile.new(path)
end
