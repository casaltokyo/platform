# What a social network accepts.
#
# longest is how long a text can be, or nil when the network does not say. ratios are the widths for a height of
# 1 that it shows without cutting. box is the largest picture, in pixels, and most_bytes the heaviest. app is where its
# application opens. The figures were read in December 2026: those of X in docs.x.com, and those of Meta in the
# reference of its API.
class SocialDraft::Network < Data.define(:name, :longest, :ratios, :box, :most_bytes, :app)
  # X counts most characters outside the Latin, Greek and Cyrillic alphabets as two, and any address as 23.
  # From the configuration of its library twitter-text.
  SINGLE = [0..4351, 8192..8205, 8208..8223, 8242..8247]
  EMOJI = /\p{Emoji_Presentation}|\u{FE0F}|\u{20E3}/
  HOST = /(?:https?:\/{2})?(?:[a-z\d](?:[a-z\d-]*[a-z\d])?\.)+[a-z]{2,}(?![\w@])(?::\d+)?/i
  PATH = %r{[/?#](?:[\w\-.~:/?#@!$&'()*+,;=%]*[\w\-/#=&%~+])?}
  ADDRESS = /(?<![\w@.\-\/])#{HOST}(?:#{PATH})?/
  ADDRESS_COUNTS = 23

  ALL = [
    new(name: "instagram", longest: 2_200, ratios: 0.8..1.91, box: [1080, 1350], most_bytes: 8_000_000, app: "https://www.instagram.com/"),
    new(name: "facebook", longest: nil, ratios: 0.8..1.91, box: [2048, 2048], most_bytes: 4_000_000, app: "https://www.facebook.com/"),
    new(name: "x", longest: 280, ratios: 0.75..2.0, box: [2048, 2048], most_bytes: 5_000_000, app: "https://x.com/intent/post")
  ].index_by(&:name)

  def label = {"instagram" => "Instagram", "facebook" => "Facebook", "x" => "X"}.fetch(name)

  def length_of(text) = (name == "x") ? weight_of(text) : text.encode("UTF-16LE").bytesize / 2

  # How much is left, below zero when the text is too long.
  def left_in(text) = (longest - length_of(text) if longest)

  # The longest beginning of the text that has this length, with an ellipsis when it was cut.
  def shorten(text, to:)
    return text if length_of(text) <= to

    # A character counts at least one.
    most = [text.length - 1, to].min
    cut = (0...most).bsearch { length_of(beginning(text, most - it)) <= to }
    beginning(text, most - cut) if cut
  end

  private

  # Without a space, as in Japanese, it is cut anywhere.
  def beginning(text, length) = text.truncate(length, separator: " ", omission: "…").sub(/[\s,.;:、。]+…\z/, "…")

  def weight_of(text)
    text = text.unicode_normalize(:nfc)
    text.scan(ADDRESS).size * ADDRESS_COUNTS + text.gsub(ADDRESS, "").each_grapheme_cluster.sum {
      if it.match?(EMOJI)
        2
      else
        it.codepoints.sum { |point| (SINGLE.any? { it.cover? point }) ? 1 : 2 }
      end
    }
  end
end
