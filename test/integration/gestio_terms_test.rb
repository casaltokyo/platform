require "test_helper"

class GestioTermsTest < ActionDispatch::IntegrationTest
  setup { sign_in members(:anna) }

  test "a member creates a term, adds a session to it and writes its letter" do
    get gestio_terms_path
    assert_select "li", /Tardor 2126\s+1 sessió/
    post gestio_terms_path, params: {term: {season: "winter", year: 2127}}
    term = Term.find_by!(season: "winter", year: 2127)
    assert_redirected_to gestio_term_path(term)
    follow_redirect!
    assert_select "input[name='session[price]'][value='1500']"

    post gestio_term_sessions_path(term), params: {session: {title: "", starts_at: "2127-01-24T10:00", ends_at: "2127-01-24T12:00", price: 1500}}
    assert_response :unprocessable_content
    assert_select "#title-errors [role=alert]"
    post gestio_term_sessions_path(term), params: {session: {title: "L'escola", starts_at: "2127-01-24T10:00", ends_at: "2127-01-24T12:00", price: 1700}}
    assert_redirected_to gestio_activity_text_path(term.sessions.sole, "ca")
    follow_redirect!
    assert_select "select[name='record[term_id]'] option[selected]", "Hivern 2127"
    get gestio_term_path(term)
    assert_select "li", /L'escola/
  end

  test "a session that is over is added too, and nobody can sign up" do
    term = terms(:autumn_2126)
    before = term.sessions.ids
    post gestio_term_sessions_path(term), params: {session: {title: "La sessió passada", starts_at: 2.days.ago, ends_at: 1.day.ago, price: 1700}}
    added = term.sessions.where.not(id: before).sole
    assert_redirected_to gestio_activity_text_path(added, "ca")
    assert_nil added.sign_up_opens_at
  end

  test "a term that exists is not made again, and one with sessions is not deleted" do
    post gestio_terms_path, params: {term: {season: "autumn", year: 2126}}
    assert_response :unprocessable_content
    assert_select "#season-errors", /Aquest trimestre ja existeix/
    delete gestio_term_path(terms(:autumn_2126))
    assert_equal "No es pot esborrar: té sessions. Treu-les abans d'aquest trimestre.", flash[:alert]
    assert Term.exists?(terms(:autumn_2126).id)
  end

  test "what somebody else saved meanwhile is said before it is replaced" do
    term = terms(:autumn_2126)
    get gestio_term_path(term)
    read = css_select("input[name=settings_read]").sole["value"]
    term.update! poster: photos(:sun)
    patch gestio_term_path(term), params: {settings_read: read, term: {season: "autumn", year: 2125, poster_id: ""}}
    assert_response :unprocessable_content
    assert_select "[role=alert]", /Any:\s+2126/
    patch gestio_term_path(term), params: {settings_read: css_select("input[name=settings_read]").sole["value"], term: {season: "autumn", year: 2125, poster_id: ""}}
    assert_equal ["Tardor 2125", nil], term.reload.then { [it.name, it.poster] }
  end
end
