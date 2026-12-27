require "test_helper"

class GestioTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  test "outside tests nobody enters the workspace" do
    paths = [gestio_root_path, gestio_parts_path, gestio_incidents_path]
    paths.each { assert_equal 200, get(it) }

    %w[development production].each do |environment|
      as(environment) do
        paths.each { assert_equal 404, get(it) }
        ActionController::Base.allow_forgery_protection = true
        assert_equal 404, patch(gestio_part_path("newsletter"), params: {on: "0"})
      ensure
        ActionController::Base.allow_forgery_protection = false
      end
    end
    assert Part.on?(:newsletter)
  end

  test "every page of the workspace has the menu, with an entry of each part's own" do
    get gestio_root_path

    [gestio_parts_path, gestio_incidents_path].each { assert_select "nav a[href='#{it}']" }
  end

  test "every controller of the workspace is behind the same door" do
    Rails.autoloaders.main.eager_load_dir Rails.root.join("app/controllers/gestio").to_s
    controllers = ActionController::Base.descendants.select { it.name.to_s.start_with? "Gestio::" }

    assert_operator controllers.size, :>=, 5
    assert controllers.all? { it <= Gestio::BaseController }
  end

  test "the board sees every part and switches one off and on" do
    get gestio_parts_path
    assert_select "li h2", 10

    patch gestio_part_path("newsletter"), params: {on: "0"}
    assert_not Part.on?(:newsletter)

    patch gestio_part_path("newsletter"), params: {on: "1"}
    assert Part.on?(:newsletter)
    follow_redirect!
    assert_select "[role=status]", "«Butlletí» està encesa."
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

  def as(environment)
    before, Rails.env = Rails.env, environment
    yield
  ensure
    Rails.env = before
  end
end
