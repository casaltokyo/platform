require "test_helper"
require "support/photo_refusals"
require "support/sample_photos"

class GalleriesTest < ActionDispatch::IntegrationTest
  include PhotoRefusals
  include SamplePhotos

  setup do
    everybody_allows_photos
    @walk, @album, @photo = activities(:walk), albums(:passejada), with_original(photos(:path))
  end

  test "visitors see the gallery in both languages, on the page of the activity and in the list by years" do
    {"" => "Fotos: Passejada d'hivern", "/ja" => "冬の散歩の写真"}.each do |language, title|
      get "#{language}/activitats/passejada-2026/fotos"
      assert_response :success
      assert_select "title", /\A#{title}/
      assert_select "main li a[href='#{@photo.address(:full)}'] img[srcset*='400w'][sizes]", 1
      assert_select "link[rel=alternate]", 2
      assert_select "meta[property='og:image'][content$='path-social.jpg']", 1

      get "#{language}/activitats/passejada-2026"
      assert_select "a[href='#{language}/activitats/passejada-2026/fotos']", 1

      get "#{language}/fotos"
      assert_select "section h2", "2026"
      assert_select "section a[href='#{language}/activitats/passejada-2026/fotos'] img", 1
    end
    get sitemap_path
    assert_match "/activitats/passejada-2026/fotos", response.body
  end

  test "nothing of the person who sent a photo or refused is on the page" do
    @photo.update! description_ca: nil
    refuse
    get "/activitats/passejada-2026/fotos"
    assert_select "main li img", 1
    assert_no_match "Dolors", response.body
  end

  test "a gallery that is not published, or whose activity is hidden, is not found and has no link" do
    @album.withdraw
    get "/activitats/passejada-2026/fotos"
    assert_response :not_found
    get "/activitats/passejada-2026"
    assert_select "a[href$='/fotos']", 0
    get "/fotos"
    assert_select "main section", 0

    publish
    @walk.update! hidden_at: Time.current
    ["/activitats/passejada-2026/fotos", "/ja/activitats/passejada-2026/fotos"].each do |path|
      get path
      assert_response :not_found
    end
    get "/fotos"
    assert_select "main section", 0
  end

  test "a former address of the activity leads to the gallery" do
    @walk.move_to "/activitats/passejada-al-parc"
    get "/ja/activitats/passejada-2026/fotos"
    assert_redirected_to "/ja/activitats/passejada-al-parc/fotos"
    assert_response :moved_permanently
  end

  test "the first photos that are published purge the page of the activity and the list" do
    @album.withdraw
    tags = %w[/activitats/passejada-2026 /fotos].index_with do |path|
      get path
      response.headers["cache-tag"].split(",")
    end
    EdgePurge.delete_all
    publish
    tags.each { |path, carried| assert carried.intersect?(EdgePurge.pluck(:tag).map { "t-#{it}" }), path }
  end

  test "a photo that is added to a gallery later purges its page" do
    get "/activitats/passejada-2026/fotos"
    carried = response.headers["cache-tag"].split(",")
    @album.photos.published.each { it.update! published_at: nil }
    EdgePurge.delete_all
    publish
    assert carried.intersect?(EdgePurge.pluck(:tag).map { "t-#{it}" })
  end

  test "a photo that is removed answers not found in every size" do
    photo = ready_photo(album: @album)
    addresses = photo.web_versions.map(&:address)
    addresses.each { |address| assert_equal 200, get(address) }

    sign_in members(:anna)
    perform_enqueued_jobs { post gestio_photo_removals_path, params: {photo_id: photo.id} }
    addresses.each { |address| assert_equal 404, get(address) }
    get gestio_photo_removals_path
    assert_select "li", /Tancada.*Passejada de prova.*Anna Prova/m
  end

  test "the address of a size for social networks goes on working after the credit changes" do
    photo = ready_photo(album: @album)
    earlier = photo.address(:social)
    perform_enqueued_jobs { @album.pick([photo.id], offered: [photo.id], photographer: "Pau") }

    get earlier
    assert_redirected_to photo.reload.address(:social)
    assert_equal "no-store", response.headers["cache-control"]
  end

  test "a request can begin with the address of a photo, also with one of before" do
    photo = ready_photo(album: @album)
    earlier = photo.address(:full)
    sign_in members(:anna)
    get gestio_photo_removals_path, params: {address: "https://www.example.com#{photo.address(:full)}?x=1"}
    assert_redirected_to edit_gestio_album_photo_path(@album, photo, anchor: "removal")

    perform_enqueued_jobs { @album.pick([photo.id], offered: [photo.id], photographer: "Pau") }
    assert_not_equal earlier, photo.reload.address(:full)
    get gestio_photo_removals_path, params: {address: earlier}
    assert_redirected_to edit_gestio_album_photo_path(@album, photo, anchor: "removal")
    assert_equal 404, get(earlier)

    get gestio_photo_removals_path, params: {address: "https://www.example.com/fitxers-publics/res.webp"}
    follow_redirect!
    assert_select "[role=alert]", /no és de cap foto/
  end

  test "a request stays open in the list while a network still has the photo" do
    photo, draft = ready_photo, social_drafts(:chestnuts_x_ca)
    draft.social_post.update! photo_id: photo.id
    draft.mark_posted photo_id: photo.id, by: members(:anna)
    sign_in members(:anna)

    post gestio_photo_removals_path, params: {photo_id: photo.id}
    follow_redirect!
    assert_select "[role=status]", /la petició queda oberta/
    assert_select "li", /Oberta.*encara s'ha d'esborrar/m
  end

  test "a member begins a gallery, picks photos and publishes them at once when nobody has refused" do
    sign_in members(:anna)
    dinner = activities(:dinner)
    get gestio_activity_gallery_path(dinner)
    post gestio_activity_gallery_path(dinner), params: {album_id: ""}
    follow_redirect!
    photos = Array.new(2) { ready_photo(album: dinner.reload.album) }

    get gestio_activity_gallery_path(dinner)
    assert_select "input[name='picked[]']", 2
    perform_enqueued_jobs { save dinner, picked: [photos.first.id], offered: photos.map(&:id), album: {photographer: "Pau Inventat"}, publish: "1" }
    assert_select "[role=status]", /ja són a la web/
    assert_select "#photo-check", 0

    get gestio_activity_gallery_path(dinner)
    assert_select "p", /Hi ha 1 foto a la galeria/
    get "/activitats/sopar-2126/fotos"
    assert_select "main li img", 1
    assert_equal "Foto: Pau Inventat", photos.first.reload.mark
  end

  test "with somebody to look for, the page names them and waits for the member" do
    @album.withdraw
    refusal = refuse
    children(:pau).update! photos_allowed: false
    sign_in members(:anna)

    save @walk, picked: [@photo.id], offered: [@photo.id], album: {photographer: "Dolors Prova"}, publish: "1"
    assert_select "#photo-check li", /Pau Inventat\s+\(menor sense permís\)/
    assert_select "#photo-check li", /Dolors Prova\s+\(no vol sortir a les fotos\)/
    assert_nil @photo.reload.published_at

    # Somebody else refuses while the member is looking.
    form = css_select("#photo-check form input[type=hidden]").map { [it["name"], it["value"]] }
    late = refuse("Algú altre")
    post gestio_activity_gallery_publication_path(@walk), params: URI.encode_www_form(form)
    follow_redirect!
    assert_select "[role=alert]", /No s'ha publicat res/
    assert_nil @photo.reload.published_at

    post gestio_activity_gallery_publication_path(@walk), params: {photo_ids: [@photo.id], publish_ids: [@photo.id], people: ["PhotoRefusal/#{late.id}"]}
    assert_not_nil @photo.reload.published_at
    assert_includes PhotoCheck.sole.people, "PhotoRefusal/#{refusal.id}"
  end

  test "an album that has photos already becomes the gallery, and is not that of another activity" do
    sign_in members(:anna)
    dinner = activities(:dinner)
    post gestio_activity_gallery_path(dinner), params: {album_id: albums(:dibuixos).id}
    assert_equal albums(:dibuixos), dinner.reload.album
    get gestio_activity_gallery_path(activities(:walk_1))
    assert_select "select option", text: "Passejada de prova", count: 0
    post gestio_activity_gallery_path(activities(:walk_1)), params: {album_id: @album.id}
    assert_equal @walk, @album.reload.activity
  end

  test "an album that another activity takes meanwhile stays there" do
    sign_in members(:anna)
    dinner, drawings = activities(:dinner), albums(:dibuixos)
    taken = false
    # What the other one saves right before this one gets its lock.
    other = ->(event) do
      next if taken || !event.payload[:sql].start_with?("SAVEPOINT")

      taken = true
      Album.where(id: drawings).update_all activity_id: activities(:walk_1).id
    end
    ActiveSupport::Notifications.subscribed(other, "sql.active_record") { post gestio_activity_gallery_path(dinner), params: {album_id: drawings.id} }
    assert taken
    assert_equal activities(:walk_1), drawings.reload.activity
    assert_not_equal drawings, dinner.reload.album
  end

  test "a photo that nobody can look at yet is saved, and the member reads why it is not published" do
    refuse
    photo = new_photo(album: @album)
    sign_in members(:anna)
    save @walk, picked: [@photo.id, photo.id], offered: [@photo.id, photo.id], album: {photographer: ""}, publish: "1"
    assert_select "#photo-check input[value='#{@photo.id}']", 1
    assert_select "#photo-check input[value='#{photo.id}']", 0
    assert_select "[role=status]", /encara no s'han publicat/
    assert photo.reload.in_gallery
  end

  test "publishing a text sends the member to look at its photos, and then it is published" do
    sign_in members(:anna)
    refuse
    with_original photos(:hill)
    check = gestio_activity_text_photo_check_path(@walk, "ca")

    publish_text
    assert_redirected_to check
    get check
    assert_select "#photo-check a[href$='film.mp4']", 1
    post check, params: URI.encode_www_form(css_select("#photo-check form input[type=hidden]").map { [it["name"], it["value"]] })
    follow_redirect!
    assert_select "[role=status]", /Ara ja pots publicar/
    publish_text
    assert_equal "Passejada", @walk.reload.live_edition("ca").title
  end

  test "a member takes the gallery off the site" do
    sign_in members(:anna)
    delete gestio_activity_gallery_publication_path(@walk)
    follow_redirect!
    assert_select "[role=status]"
    assert_empty @album.reload.shown_photos
    get "/activitats/passejada-2026/fotos"
    assert_response :not_found
  end

  test "an issue that was approved is looked at again when somebody has refused since" do
    issue = newsletter_issues(:autumn)
    issue.save_draft("ca", seen: issue.newest_edition("ca").mark, by: members(:anna), title: "Tardor", blocks: [{kind: "picture", photo_id: @photo.id, size: "wide"}]).publish(by: members(:anna))
    refuse
    sign_in members(:anna)
    check = gestio_newsletter_issue_text_photo_check_path(issue, "ca")
    get gestio_newsletter_issue_text_path(issue, "ca")
    assert_select "a[href=?]", check

    pass_check check
    assert_select "[role=status]", /Mirat/
    assert_select "a[href=?]", check, 0
  end

  test "an earlier text that comes back is looked at too" do
    @walk.save_draft("ca", seen: @walk.newest_edition("ca").mark, by: members(:anna), title: "Amb una foto", blocks: [{kind: "picture", photo_id: with_original(photos(:hill)).id, size: "wide"}]).publish(by: members(:anna))
    earlier = Activity.find(@walk.id).live_edition("ca")
    again = Activity.find(@walk.id)
    again.save_draft("ca", seen: earlier.mark, by: members(:anna), title: "Sense foto", blocks: []).publish(by: members(:anna))
    refuse
    sign_in members(:anna)
    bring_back = -> { post gestio_activity_text_edition_return_path(@walk, "ca", earlier) }

    bring_back.call
    check = gestio_activity_text_photo_check_path(@walk, "ca", edition_id: earlier)
    assert_redirected_to check
    pass_check check
    bring_back.call
    assert_equal "Amb una foto", Activity.find(@walk.id).live_edition("ca").title
  end

  test "a page that was hidden is looked at before visitors see it again" do
    @walk.save_draft("ca", seen: @walk.newest_edition("ca").mark, by: members(:anna), title: "Amb una foto", blocks: [{kind: "picture", photo_id: with_original(photos(:hill)).id, size: "wide"}]).publish(by: members(:anna))
    @album.withdraw
    @walk.update! hidden_at: Time.current
    refuse
    sign_in members(:anna)

    post gestio_activity_visibility_path(@walk)
    check = gestio_activity_text_photo_check_path(@walk, "ca", edition_id: Activity.find(@walk.id).live_edition("ca"))
    assert_redirected_to check
    assert @walk.reload.hidden_at
    pass_check check
    post gestio_activity_visibility_path(@walk)
    assert_nil @walk.reload.hidden_at
  end

  test "a phase whose text has a photo leads to the people to look for" do
    dinner = activities(:dinner)
    dinner.save_draft("ca", seen: dinner.newest_edition("ca").mark, by: members(:anna), title: "Sopar", blocks: [{kind: "picture", photo_id: photos(:hill).id, size: "wide"}])
    refuse
    sign_in members(:anna)
    patch gestio_activity_phase_path(dinner), params: {phase: "details", text_language: "ca", seen: Activity.find(dinner.id).first_text_mark}
    assert_redirected_to gestio_activity_text_photo_check_path(dinner, "ca")
  end

  test "a photo that is on the site can be looked at again, so that it can be a poster" do
    refuse
    post = posts(:calcotada)
    assert_not post.update(poster_id: @photo.id)
    sign_in members(:anna)
    pass_check gestio_activity_gallery_path(@walk), to: gestio_activity_gallery_publication_path(@walk)
    assert_select "[role=status]", /Mirat/
    assert_select "#photo-check", 0
    assert Post.find(post.id).update(poster_id: @photo.id)
  end

  test "the gallery of a page that was hidden is looked at before visitors see it again" do
    @walk.update! hidden_at: Time.current
    refuse
    sign_in members(:anna)
    post gestio_activity_visibility_path(@walk)
    assert_redirected_to gestio_activity_gallery_path(@walk, anchor: "photo-check")
    assert @walk.reload.hidden_at

    pass_check gestio_activity_gallery_path(@walk), to: gestio_activity_gallery_publication_path(@walk)
    post gestio_activity_visibility_path(@walk)
    assert_nil @walk.reload.hidden_at
  end

  test "looking at the photos of a hidden page publishes none, also when somebody opens the page meanwhile" do
    @walk.update! hidden_at: Time.current
    @photo.update! published_at: nil
    refuse
    sign_in members(:anna)
    get gestio_activity_gallery_path(@walk)
    assert_select "#photo-check input[type=submit][value*='publica']", 0
    form = css_select("#photo-check form input[type=hidden]").map { [it["name"], it["value"]] }

    @walk.update! hidden_at: nil
    post gestio_activity_gallery_publication_path(@walk), params: URI.encode_www_form(form)
    assert_equal [1, nil], [PhotoCheck.where(photo: @photo).count, @photo.reload.published_at]
  end

  test "a photo that left the site while a member was looking does not come back" do
    refuse
    sign_in members(:anna)
    get gestio_activity_gallery_path(@walk)
    form = css_select("#photo-check form input[type=hidden]").map { [it["name"], it["value"]] }

    @album.withdraw
    post gestio_activity_gallery_publication_path(@walk), params: URI.encode_www_form(form)
    assert_equal [1, nil], [PhotoCheck.where(photo: @photo).count, @photo.reload.published_at]
  end

  test "a page with a photo that is not ready yet does not open while somebody has to be looked for in it" do
    @walk.update! hidden_at: Time.current
    @photo.update! mark: nil, state: "pending"
    @photo.web_versions.delete_all
    refuse
    sign_in members(:anna)
    post gestio_activity_visibility_path(@walk)
    assert @walk.reload.hidden_at
    follow_redirect!
    assert_select "[role=alert]", /continua amagada/
  end

  test "a term says why a photo cannot be its poster" do
    refuse
    sign_in members(:anna)
    term = terms(:autumn_2126)
    get gestio_term_path(term)
    patch gestio_term_path(term), params: {settings_read: css_select("input[name=settings_read]").sole["value"], term: {season: term.season, year: term.year, poster_id: @photo.id}}
    assert_response :unprocessable_content
    assert_select "#poster-errors [role=alert]", /hi pot sortir algú/
  end

  private

  def pass_check(address, to: address)
    get address
    assert_select "#photo-check", /Dolors Prova/
    post to, params: URI.encode_www_form(css_select("#photo-check form input[type=hidden]").map { [it["name"], it["value"]] })
    follow_redirect!
  end

  def publish = assert(@album.reload.publish(photo_ids: @album.to_publish.ids, by: members(:anna)))

  def save(activity, **params)
    patch gestio_activity_gallery_path(activity), params: params
    follow_redirect!
  end

  def publish_text
    blocks = {Block.new_id => {kind: "picture", photo_id: photos(:hill).id, caption: "", link: "", size: "wide"}, Block.new_id => {kind: "video", site_file_id: site_files(:film).id, link: "", caption: ""}}
    patch gestio_activity_text_publication_path(@walk, "ca"), params: {seen: @walk.reload.newest_edition("ca").mark, title: "Passejada", blocks:}
  end
end
