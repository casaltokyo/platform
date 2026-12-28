require "test_helper"

class GestioTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup { sign_in members(:anna) }

  test "every page of the workspace has the menu, with the entries of each part in their group" do
    get gestio_root_path

    assert_select "meta[name=turbo-cache-control][content=no-cache]"
    ["header > div nav", "dialog nav"].each do |menu|
      assert_equal [["Missatges", "Anuncis d'altres grups", "Bústia", "Torns de guàrdia"], ["Activitats", "Activitats", "Llocs", "Activitats de cada any", "Anys de subvenció", "Calendaris de Google", "Paquets de classes", "Preus de les classes", "Activitats repetides", "Tasques", "Manuals", "Patufets", "Xarxes socials"], ["Diners", "Comptes", "Justificació", "Comparació amb Stripe", "Despeses", "Pagaments", "Devolucions", "Reemborsaments", "Altres entitats"], ["Persones", "Membres", "Contactes", "Qui no vol sortir a les fotos", "Butlletins"], ["La web", "Pàgines", "Notícies", "Menú", "Correccions", "La web antiga", "Textos legals", "Fotos", "Fotos per mirar", "Fotos retirades", "Fitxers"], ["Configuració", "El meu compte", "Glossari", "Canvis des d'un moment", "Discord", "Incidències", "Parts", "Guies", "Adreça registrada"]],
        css_select("#{menu} > ul > li").map { |group| group.css("button, a").map { it.text.squish } }
      assert_select "#{menu} [aria-current]", 0
    end
  end

  test "the menu marks the entry of the open page and its group, also on a page below it" do
    {gestio_posts_path => [["La web", "true"], ["Notícies", "page"]], gestio_post_text_path(posts(:calcotada), "ca") => [["La web", "true"], ["Notícies", "true"]],
     gestio_venues_path => [["Activitats", "true"], ["Llocs", "page"]], gestio_members_path => [["Persones", "true"], ["Membres", "page"]], gestio_family_path(families(:patufet)) => [["Persones", "true"], ["Contactes", "true"]]}.each do |path, marked|
      get path
      ["header > div nav", "dialog nav"].each { |menu| assert_equal marked, css_select("#{menu} [aria-current]").map { [it.text.squish, it["aria-current"]] }, path }
    end
    get gestio_root_path
    assert_select "dialog [data-disclosure-open-value=false]", 6
    assert_select "dialog [data-disclosure-open-value=true]", 0
    get gestio_posts_path
    assert_select "dialog [data-disclosure-open-value=true] > button", "La web"
  end

  test "the start page shows everything that the menu has" do
    get gestio_root_path

    assert_select "main h2", 6
    assert_select "main h2", "Diners"
    assert_select "main a[href='#{gestio_expenses_path}']", "Despeses"
    assert_select "main h2", "Persones"
    assert_select "main h2", "La web"
    assert_equal css_select("dialog nav a").pluck("href"), css_select("main a").pluck("href")
  end

  test "every list of the workspace is in the menu" do
    lists = Rails.application.routes.routes.select { it.defaults[:controller]&.start_with?("gestio/") && it.defaults[:action] == "index" && it.required_parts.empty? }.map(&:name)
    # These two are pieces of a form.
    lists -= %w[gestio_photo_choices gestio_photo_thumbnails]

    assert_operator lists.size, :>=, 8
    assert_empty lists.map { "#{it}_path" } - WorkspaceMenu.groups.flat_map(&:entries).map(&:route)
  end

  test "every controller of the workspace is behind the same door" do
    Rails.autoloaders.main.eager_load_dir Rails.root.join("app/controllers/gestio").to_s
    controllers = ActionController::Base.descendants.select { it.name.to_s.start_with? "Gestio::" }

    assert_operator controllers.size, :>=, 6
    assert controllers.all? { it <= Gestio::BaseController }
  end

  test "the board sees every part and switches one off and on" do
    get gestio_parts_path
    assert_select "li h2", 14

    patch gestio_part_path("newsletter"), params: {on: "0"}
    assert_not Part.on?(:newsletter)

    patch gestio_part_path("newsletter"), params: {on: "1"}
    assert Part.on?(:newsletter)
    follow_redirect!
    assert_select "[role=status]", "«Butlletí» està encesa."
  end

  test "the page says what the switch of the mail does" do
    get gestio_parts_path

    assert_select "#mail_to_everybody", /només arriben als membres de la junta/
  end

  test "the switch of a part without its key leaves it off and names the key" do
    Part[:card_payments].switch_off

    on_the_server stripe_publishable_key: "x", stripe_webhook_secret: "x" do
      patch gestio_part_path("card_payments"), params: {on: "1"}
      follow_redirect!
    end

    assert_not Part.on?(:card_payments)
    assert_select "[role=alert]", "No es pot encendre «Pagament amb targeta»: claus que falten: stripe_secret_key."
    assert_select "#card_payments", /Claus que falten: stripe_secret_key/
  end

  test "the board reads an incident and tries it again" do
    incident = failed_mail

    get gestio_incidents_path
    assert_select "##{ActionView::RecordIdentifier.dom_id incident}" do
      assert_select "h2", "Un correu que no ha sortit"
      assert_select "p", /…@example.org/
    end

    Rails.configuration.x.mail_allow_list.push "other@example.org"
    perform_enqueued_jobs { post gestio_incident_retry_path(incident) }

    assert_equal 1, Fake::PostmarkGateway.sent.size
    follow_redirect!
    assert_select "main", /No hi ha cap incidència oberta/
  ensure
    Rails.configuration.x.mail_allow_list.delete "other@example.org"
  end

  test "the board closes an incident without trying it again" do
    incident = failed_mail
    post gestio_incident_closure_path(incident)

    assert_not_nil incident.reload.closed_at
    assert_equal 404, post(gestio_incident_retry_path(incident))
    assert_empty Fake::PostmarkGateway.sent
  end

  test "an incident with nothing to try again offers only to close it" do
    incident = Incident.leave(ArgumentError.new("wrong"), key: "sample", kind: "mail_job") && Incident.sole

    get gestio_incidents_path
    assert_select "form[action='#{gestio_incident_closure_path incident}']"
    assert_select "form[action='#{gestio_incident_retry_path incident}']", 0

    post gestio_incident_retry_path(incident)
    follow_redirect!
    assert_select "[role=alert]"
  end

  private

  class GreetingMailer < ApplicationMailer
    def hello = mail(to: "other@example.org", subject: "Hola", body: "Hola", content_type: "text/plain")
  end

  def failed_mail
    perform_enqueued_jobs { GreetingMailer.hello.deliver_later }
    Incident.unsolved.sole
  end
end
