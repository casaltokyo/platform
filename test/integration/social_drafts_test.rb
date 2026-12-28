require "test_helper"
require "support/sample_bookings"
require "support/sample_photos"

class SocialDraftsTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier
  include SampleBookings
  include SamplePhotos

  setup do
    PhotoRefusal.delete_all
    Child.update_all photos_allowed: true
    @anna = members(:anna)
    @post = social_posts(:chestnuts)
    @activity = @post.activity
    @draft = social_drafts(:chestnuts_x_ca)
    sign_in @anna
  end

  test "the page of an activity has its six texts, and a member of the board only opens it" do
    open_post
    assert_select "textarea", 6
    assert_select "textarea[lang=ja]", 3
    assert_select "##{dom_id @draft, :length}", /\A\d+ de 280 caràcters\z/
    assert_select "[role=note]", 0
    assert_equal 3, css_select("img[src*=imatges]").map { it["src"][/imatges\/(\w+)/, 1] }.uniq.size

    get gestio_activity_text_path(@activity, "ca")
    assert_select "a[href='#{gestio_activity_social_post_path @activity}']"

    reset!
    get gestio_activity_social_post_path(@activity)
    assert_redirected_to %r{/entra\z}
  end

  test "an activity from before has its texts when a member asks, and one of another kind says why it has none" do
    dinner = activities(:dinner)
    get gestio_activity_social_post_path(dinner)
    assert_select "textarea", 0
    2.times { post gestio_activity_social_post_path(dinner) }
    follow_redirect!
    assert_select "textarea", 6
    assert_select "[role=note]", text: /encara no té el text publicat en japonès/, count: 3
    assert_equal 1, dinner.social_posts.count

    get gestio_activity_social_post_path(activities(:board_meeting))
    assert_select "p", /Aquest tipus d'activitat no té textos/
    get gestio_activity_social_post_path(activities(:secret))
    assert_select "p", /Quan anunciïs la data/
  end

  test "each phase has its tab, and the page says when an activity is cancelled or cannot be opened yet" do
    @activity.social_posts.create! phase: "save_the_date"
    open_post fase: "save_the_date"
    assert_select "nav[aria-label=Fases] a", 2
    assert_select "nav[aria-label=Fases] a[aria-current=page]", "Anunci de la data"
    assert_select "textarea", 6

    @activity.cancel by: @anna
    @activity.update! hidden_at: Time.current
    open_post
    assert_equal 2, css_select("main > p[role=note], main p[role=note]").count { it.text.match?(/anul·lada|encara no poden obrir/) }
  end

  test "a text is saved, follows the activity again, and is kept as it is on the screen when it is posted" do
    save "Vine a la castanyada!"
    follow_redirect!
    assert_select "textarea", "Vine a la castanyada!"
    save ""
    assert_nil @draft.reload.text
    save @draft.words
    assert_nil @draft.reload.text

    mark_posted "Vine de seguida!"
    follow_redirect!
    assert_select "[role=status]", /Publicat per Anna Prova/
    assert_select "textarea", 0
    assert_equal ["Vine de seguida!", photos(:poster)], [@draft.reload.text, @draft.photo]
    mark_posted "Un altre"
    assert_equal "Vine de seguida!", @draft.reload.text

    delete gestio_social_draft_posting_path(@draft)
    assert_not @draft.reload.posted?
  end

  test "what is kept as posted was on the screen, also when the activity changed after the page was opened" do
    get gestio_social_draft_path(@draft)
    copied = @draft.words
    params = {settings_read:, photo_id: photos(:poster).id, social_draft: {text: copied.gsub("\n", "\r\n"), written_from: @draft.mark_of_activity}}
    @activity.update! starts_at: @activity.starts_at + 1.day, ends_at: @activity.ends_at + 1.day
    assert_not_equal copied, SocialDraft.find(@draft.id).words

    post gestio_social_draft_posting_path(@draft), params: params
    assert_equal [copied, true], @draft.reload.then { [it.text, it.posted?] }
  end

  test "a picture that somebody else has changed meanwhile is not saved over" do
    open_post
    form = css_select("form[action='#{gestio_social_post_path @post}'] input[name=settings_read]").sole["value"]
    @post.update! photo_id: photos(:sun).id

    patch gestio_social_post_path(@post), params: {settings_read: form, social_post: {photo_id: photos(:hill).id}}
    follow_redirect!
    assert_match(/algú ha canviat la imatge mentrestant/, response.body)
    assert_equal photos(:sun), @post.reload.photo
  end

  test "the page opens when a proposal waits and the names of children were read for the check" do
    family = families(:patufet)
    family.children.update_all photos_allowed: nil
    PhotoRefusal.create! name: "Dolors Prova", source: "message"
    confirmed(people: [{category: "minor", name: "Pau"}], email_address: family.contacts.first.email_address)
    propose

    open_post
    assert_select "#photo-check li", /Pau Inventat/
    assert_select "p", /Proposta de l'assistent/
    get gestio_social_draft_path(@draft)
    assert_select "p", /Proposta de l'assistent/
  end

  test "a text that somebody else has changed is not saved over, nor marked as posted" do
    get gestio_social_draft_path(@draft)
    form = settings_read
    @draft.update! SocialDraft.typed("El del Bernat", mark: @draft.mark_of_activity)

    patch gestio_social_draft_path(@draft), params: {settings_read: form, social_draft: {text: "El meu", written_from: "x"}}
    assert_response :unprocessable_content
    assert_select "form [role=alert]", /El del Bernat/
    post gestio_social_draft_posting_path(@draft), params: {settings_read: form, social_draft: {text: "El meu", written_from: "x"}, photo_id: ""}
    assert_response :unprocessable_content
    assert_equal ["El del Bernat", false], @draft.reload.then { [it.text, it.posted?] }
  end

  test "a text that is too long is saved and says by how much" do
    save "a" * 281
    follow_redirect!
    assert_select "##{dom_id @draft, :length}.font-bold", "Sobra 1 caràcter: n'hi caben 280."
    save "a" * 10_001
    assert_response :unprocessable_content
    assert_select "##{dom_id @draft, :errors}"
  end

  test "the picture is a JPEG for its network, to see and to download, and only the one that the page shows" do
    photo = ready_photo(draw(1200, 1700))
    open_post
    form = css_select("form[action='#{gestio_social_post_path @post}'] input[name=settings_read]").sole["value"]
    patch gestio_social_post_path(@post), params: {settings_read: form, social_post: {photo_id: photo.id}}
    open_post

    download = css_select("#x a[download]").sole["href"]
    addresses = {"instagram" => [1080, 1350], "x" => [1275, 1700]}.transform_keys { |network| css_select("##{network} img").sole["src"] }
    addresses.each do |address, size|
      get address
      assert_equal ["image/jpeg", "no-store"], response.headers.values_at("Content-Type", "Cache-Control")
      assert_match(/\Ainline/, response.headers["Content-Disposition"])
      picture = Vips::Image.new_from_buffer(response.body, "")
      assert_equal size, [picture.width, picture.height]
    end
    get download
    assert_match(/\Aattachment; filename="x.jpg"/, response.headers["Content-Disposition"])

    [{photo: photos(:hill).id}, {}].each do
      get gestio_social_post_picture_path(@post, "x", **it)
      assert_response :not_found
    end
    get gestio_social_post_picture_path(@post, "tiktok", photo: photo.id)
    assert_response :not_found
  end

  test "nobody gets the picture until somebody has looked for those who refused, by name" do
    photo = ready_photo(draw(1200, 800))
    @post.update! photo_id: photo.id
    address = gestio_social_post_picture_path(@post, "x", photo: photo.id)
    get address
    assert_response :success

    PhotoRefusal.create! name: "Dolors Prova", source: "message"
    get address
    assert_response :not_found
    open_post
    assert_select "img[src*=imatges], a[download]", 0
    assert_equal [nil], css_select("input[name=photo_id][form]").pluck("value").uniq
    get gestio_social_draft_path(@draft)
    assert_nil css_select("input[name=photo_id]").sole["value"]
    open_post
    assert_select "#photo-check li", /Dolors Prova\s+\(no vol sortir a les fotos\)/
    people = css_select("#photo-check input[name='people[]']").pluck("value")
    PhotoRefusal.create! name: "Pere Prova", source: "message"

    post gestio_social_post_photo_check_path(@post), params: {photo_id: photo.id, people:}
    follow_redirect!
    assert_select "#photo-check li", 1
    assert_select "#photo-check li", /Pere/
    post gestio_social_post_photo_check_path(@post), params: {photo_id: photo.id, people: PhotoRefusal.all.map { "PhotoRefusal/#{it.id}" }}
    get address
    assert_response :success
    assert_equal @anna, PhotoCheck.sole.checked_by
    get gestio_social_draft_path(@draft)
    assert_equal photo.id, css_select("input[name=photo_id]").sole["value"]
  end

  test "whoever sees the name of a child in the check is written down" do
    family = families(:patufet)
    family.children.update_all photos_allowed: nil
    confirmed(people: [{category: "minor", name: "Pau"}], email_address: family.contacts.first.email_address)

    get gestio_social_posts_path
    assert_no_difference(-> { AccessRecord.count }) { get gestio_social_posts_path }
    assert_difference(-> { AccessRecord.count }, family.children.count + 1) { open_post }
    assert_select "#photo-check li", /Pau Inventat\s+\(menor sense permís\)/
  end

  test "nobody is asked to look for people in a picture that does not show yet" do
    PhotoRefusal.create! name: "Dolors Prova", source: "message"
    open_post
    assert_select "#photo-check", 1

    @post.picture.update_columns state: "pending"
    @post.picture.web_versions.delete_all
    open_post
    assert_select "#photo-check", 0
    assert_select "img[src*=imatges], a[download]", 0
    assert_select "p", I18n.t("gestio.social_posts.post.picture_waiting", locale: :ca)
  end

  test "two children with one name are two lines of the check, as many as the button answers for" do
    PhotoRefusal.delete_all
    Child.update_all photos_allowed: true
    @activity.update! asks: %w[children]
    confirmed(people: [{category: "minor", name: "Pere", age: 7}, {category: "minor", name: "Pere", age: 9}])
    @activity.update! asks: []
    booking = confirmed(people: [{category: "infant"}], email_address: "altra@example.com")
    @post.picture.update_columns created_at: @activity.starts_at

    open_post
    assert_equal ["Algú sense nom, de la reserva de #{booking.name}", "Pere", "Pere"], css_select("#photo-check li").map { it.text.squish.delete_suffix(" (menor sense permís)") }.sort
    assert_select "#photo-check input[name='people[]']", 3
  end

  test "a child that is only compared with a booking is not written down as opened or downloaded" do
    PhotoRefusal.delete_all
    Child.update_all photos_allowed: true
    family = families(:patufet)
    @activity.update! asks: %w[children]
    booking = confirmed(people: [{category: "minor", name: "Pau", age: 7}], email_address: family.contacts.first.email_address)
    assert_equal [nil], booking.attendees.map(&:photos_allowed)
    @post.update! photo: ready_photo

    assert_no_difference -> { AccessRecord.count } do
      open_post
      get css_select("img[src*=imatges]").first["src"]
      assert_equal "image/jpeg", response.media_type
    end
  end

  test "the list says what is missing, and which photos have to go until somebody has done it" do
    get gestio_social_posts_path
    assert_select "##{dom_id @post}", /Falta publicar: Instagram en català, .*X en japonès/
    @post.drafts.each { it.mark_posted(photo_id: photos(:hill).id, by: @anna) unless it == @draft }
    get gestio_social_posts_path
    assert_select "##{dom_id @post}", /Falta publicar: X en català\./
    assert_select "#to-take-down", 0

    photos(:hill).destroy!
    get gestio_social_posts_path
    assert_select "section[aria-labelledby=to-take-down] li", 5
    get gestio_tasks_path
    assert_select "li a", text: /\A#{Regexp.escape @activity.name}, Instagram en japonès\z/, count: 1
    draft = social_drafts(:chestnuts_instagram_ja)
    get gestio_social_draft_path(draft)
    assert_select "p", /Esborra-la també d'allà/
    post gestio_social_draft_takedown_path(draft)
    follow_redirect!
    assert_select "p", /Foto esborrada de la xarxa per Anna Prova/
    get gestio_social_posts_path
    assert_select "section[aria-labelledby=to-take-down] li", 4

    delete gestio_activity_path(@activity)
    assert Activity.exists?(@activity.id)
  end

  test "the assistant proposes a text, and it counts only when a member uses it" do
    get gestio_social_draft_path(@draft)
    assert_select "form[action='#{proposal_path}'] button", "Demana un text a l'assistent"
    Fake::OpenRouterGateway.answers["social_text"] = {text: "Vine a menjar castanyes!"}
    post proposal_path, as: :turbo_stream
    assert_select "[data-controller=wait]"
    get proposal_path, as: :turbo_stream
    assert_response :no_content
    perform_enqueued_jobs
    get proposal_path, as: :turbo_stream
    assert_select "p", /Proposta de l'assistent/
    assert_nil @draft.reload.text

    get gestio_social_draft_path(@draft)
    form = css_select("input[name=seen][form='#{css_select("form[action='#{proposal_path}']").first["id"]}']").sole["value"]
    patch proposal_path, params: {proposal: @draft.proposal.id, seen: form}
    assert_equal "Vine a menjar castanyes!\n\n#{@activity.page_url("ca")}", @draft.reload.text
    assert_not @draft.outdated?
    patch proposal_path, params: {proposal: @draft.proposal.id, seen: form}
    follow_redirect!
    assert_select "[role=alert]", /No s'ha fet/
  end

  test "a proposal is not used over a text that somebody wrote meanwhile, nor when it is discarded or outdated" do
    seen = @draft.settings_mark
    proposal = propose
    @draft.update! text: "Escrit mentrestant", written_from: @draft.mark_of_activity
    patch proposal_path, params: {proposal: proposal.id, seen:}
    follow_redirect!
    assert_select "[role=alert]", /No s'ha fet/
    assert_equal ["Escrit mentrestant", nil], [@draft.reload.text, proposal.reload.decision]

    delete proposal_path, params: {proposal: proposal.id}
    assert proposal.reload.discarded?
    proposal = propose
    @activity.update! ends_at: @activity.ends_at + 1.hour
    get gestio_social_draft_path(@draft)
    assert_select "p", /l'activitat ha canviat i ja no serveix/
    assert_not SocialDraft.find(@draft.id).use(proposal, seen: @draft.settings_mark, by: @anna)
  end

  test "without the key nothing speaks of the assistant, and the rest works" do
    [[{}, 0], [{openrouter_api_key: "key"}, 6]].each do |keys, buttons|
      on_the_server(**keys) { open_post }
      assert_select "textarea", 6
      assert_select "form[action*=proposta]", buttons
    end
  end

  private

  def open_post(**) = get(gestio_activity_social_post_path(@activity, **)).then { assert_response :success }
  def proposal_path = gestio_social_draft_proposal_path(@draft)
  def settings_read = css_select("form input[name=settings_read]").sole["value"]

  def save(text)
    get gestio_social_draft_path(@draft)
    patch gestio_social_draft_path(@draft), params: {settings_read:, social_draft: {text:, written_from: SocialDraft.find(@draft.id).mark_of_activity}}
  end

  def mark_posted(text)
    get gestio_social_draft_path(@draft)
    post gestio_social_draft_posting_path(@draft), params: {settings_read: css_select("form input[name=settings_read]").first&.[]("value"), social_draft: {text:, written_from: "x"}, photo_id: @post.picture.id}
  end

  def propose
    perform_enqueued_jobs { @draft.ask_for_proposal(by: @anna) }
    @draft.proposal.tap { assert it.done? }
  end
end
