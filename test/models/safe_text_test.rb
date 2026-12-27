require "test_helper"

class SafeTextTest < ActiveSupport::TestCase
  test "nothing that runs is left, and the words around it are" do
    dirty = <<~HTML
      <p onclick="steal()">Hola <script>alert(1)</script><strong onmouseover="x()">a tothom</strong></p>
      <img src="x" onerror="alert(1)"><iframe src="https://example.com"></iframe><style>p { color: red }</style>
      <svg><script>alert(1)</script></svg><form action="/x"><input name="a"></form><p style="position:fixed">Adéu</p>
    HTML

    assert_equal "<p>Hola <strong>a tothom</strong></p>\n<p>Adéu</p>", SafeText.clean(dirty).gsub(/\s*\n\s*/, "\n").strip
  end

  test "only links to the web, to mail, to a telephone and to our own pages stay" do
    %w[https://example.com/a?b=1 http://example.com mailto:hola@example.com tel:+34000 /qui-som #programa].each do |address|
      assert_equal %(<a href="#{address}">x</a>), SafeText.clean(%(<a href="#{address}" target="_blank" onclick="y()">x</a>))
    end

    ["javascript:alert(1)", " JaVaScript:alert(1)", "java\nscript:alert(1)", "&#106;avascript:alert(1)", "data:text/html,x", "vbscript:x", "file:///etc/passwd", "/\\example.com", "example.com"].each do |address|
      assert_equal "<a>x</a>", SafeText.clean(%(<a href="#{address}">x</a>)), address
    end
  end

  test "headings, lists, quotes, lines and tables stay, and a page keeps one main title" do
    kept = "<h2>a</h2><h3>b</h3><ul><li><em>c</em></li></ul><ol><li><u>d</u></li></ol><blockquote>e</blockquote><hr>" \
      "<figure><table><tbody><tr><th>f</th><td colspan=\"2\">g</td></tr></tbody></table></figure>"

    assert_equal kept, SafeText.clean(kept)
    assert_equal "<h2>a</h2>", SafeText.clean("<h1>a</h1>")
  end

  test "marked words have one colour, whatever was written, and nothing else keeps a style" do
    assert_equal %(<p><mark style="#{SafeText::HIGHLIGHT}">a</mark></p>), SafeText.clean('<p style="color: blue"><mark class="x" style="position: fixed; color: blue">a</mark></p>')
  end

  test "a space before an address of our own changes nothing" do
    assert_equal '<a href="/ja/qui-som">x</a>', SafeText.clean('<a href=" /qui-som">x</a>', locale: :ja)
  end

  test "a link to our own site stays in the language of the page" do
    text = '<a href="/qui-som">a</a><a href="/ja/blog">b</a><a href="//example.com">c</a>'

    assert_equal text, SafeText.clean(text, locale: :ca)
    file = %(<a href="#{site_files(:programme).address}">d</a>)
    assert_equal file, SafeText.clean(file, locale: :ja)
    assert_equal '<a href="/ja/qui-som">a</a><a href="/ja/blog">b</a><a href="//example.com">c</a>', SafeText.clean(text, locale: :ja)
  end
end
