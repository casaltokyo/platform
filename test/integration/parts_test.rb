require "test_helper"

class PartsTest < ActionDispatch::IntegrationTest
  test "while the public site is off, the pages for signing in lead to none of its pages" do
    get "/ja/entra"
    assert_select "header a[href='/ja']", minimum: 2

    parts(:public_site).switch_off
    get "/ja/entra"
    assert_select "header a img[alt]"
    assert_select "header a[href='/ja']", 0
  end

  # Stands for the community page and for a page that links to it.
  class CommunityController < ApplicationController
    def show = render(plain: "Comunitat")
    def menu = render(inline: "<%= link_to 'Comunitat', '/comunitat' if part_on? :community_page %>")
  end

  test "a public part that is on answers and is linked" do
    visit_community { assert_equal [200, true], [status("/comunitat"), linked?] }
  end

  test "a public part that is off answers not found, and nothing links to it" do
    Part[:community_page].switch_off

    visit_community { assert_equal [404, false], [status("/comunitat"), linked?] }
  end

  test "the public site is one of the parts" do
    assert_equal 200, status(root_path)
    Part[:public_site].switch_off
    assert_equal 404, status(root_path)
    assert_equal 200, status("/up")
  end

  test "a route for a part that does not exist is an error" do
    assert_raises(KeyError) { with_routing { |routes| routes.draw { part(:comunity) {} } } }
  end

  private

  def visit_community
    with_routing do |routes|
      routes.draw do
        get "menu", to: "parts_test/community#menu"
        part(:community_page) { get "comunitat", to: "parts_test/community#show" }
      end
      yield
    end
  end

  def status(path) = get(path)

  def linked?
    get "/menu"
    assert_response :success
    response.body.include? "/comunitat"
  end
end
