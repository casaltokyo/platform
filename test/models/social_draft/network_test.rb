require "test_helper"

class SocialDraft::NetworkTest < ActiveSupport::TestCase
  X = SocialDraft::NETWORKS["x"]

  test "X counts as its documentation says" do
    {
      "Hello, world! 👋" => 16, "Reunió · l·l – «això» “sí”" => 26, "焼き栗の会" => 10, "東京 Tokyo" => 10,
      "👾" => 2, "🙋🏽" => 2, "👨‍👩‍👧‍👦" => 2, "❤️" => 2, "1️⃣" => 2, "3.000 ¥" => 7, "3,000円" => 7, "e\u0301" => 1, "…" => 2, "a\n\nb" => 4
    }.each { |text, length| assert_equal length, X.length_of(text), text }
  end

  test "X counts any address as 23, with or without its beginning, and nothing else" do
    long = "https://www.example.com/activitats/#{"castanyada-" * 20}2126"
    {
      long => 23, "http://example.com" => 23, "www.casal.tokyo" => 23, "casal.tokyo" => 23, "Mira #{long}." => 29, "(#{long})" => 25,
      "詳細は#{long}をご覧ください" => 6 + 23 + 14, "https://example.com/a?b=c&d=1#e" => 23, "#{long} #{long}" => 47,
      "info@casal.tokyo" => 16, "16:00-22:00" => 11, "1.500" => 5, "Fi." => 3
    }.each { |text, length| assert_equal length, X.length_of(text), text }
  end

  test "the others count as a browser does, and Facebook does not say how much fits" do
    assert_equal [2_200, nil, 280], SocialDraft::NETWORKS.values.map(&:longest)
    assert_equal 7, SocialDraft::NETWORKS["instagram"].length_of("焼き栗の会👋")
    assert_equal 2_100, SocialDraft::NETWORKS["instagram"].left_in("a" * 100)
    assert_nil SocialDraft::NETWORKS["facebook"].left_in("a")
  end

  test "a text is cut between words, or anywhere in Japanese, and never beyond its length" do
    assert_equal "Una tarda", X.shorten("Una tarda", to: 9)
    assert_equal "Una tarda…", X.shorten("Una tarda, plegats i contents", to: 14)
    assert_equal "みんなで…", X.shorten("みんなで料理をして楽しむ", to: 11)
    long = "Mira https://example.com/#{"a" * 100} i vine amb tothom"
    assert_equal "Mira https://example.com/#{"a" * 100} i vine…", X.shorten(long, to: 37)
    assert_nil X.shorten("Electroencefalograma", to: 1)
    text = "Paraules i més paraules d'una tarda 焼き栗の会 " * 9
    (10..280).step(7) { |most| assert_operator X.length_of(X.shorten(text, to: most)), :<=, most }
  end
end
