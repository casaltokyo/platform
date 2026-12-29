class Wix::OldPost < Wix::OldText
  def model = Post
  def language = @data.fetch("language")

  # One in Japanese is only below /ja, which the site does not say.
  def old_path = "#{"/ja" if language == "ja"}#{@data.fetch("url").fetch("path")}"

  def pair = @data["translationId"].presence

  def rank = @data.fetch("firstPublishedDate")

  def settings(media, author:)
    note({reason: :cover_not_a_picture, detail: title}) if cover_shown? && !whole_cover
    {published_at: @data.fetch("firstPublishedDate"), author:, poster_id: poster(media)}
  end

  def writer = @data["memberId"]
  def year = Time.zone.parse(@data.fetch("firstPublishedDate")).year

  private

  # The rest says when it was saved, which is no change of the text.
  def whole_document = @data.fetch("richContent").slice("nodes")
  def settings_there = [whole_cover, @data.fetch("firstPublishedDate")]

  def cover_shown? = @data.dig("media", "wixMedia").present? && @data.dig("media", "displayed") != false

  # The site gives a picture as an object or as one address that begins with wix:image://v1/.
  def whole_cover
    return unless cover_shown?

    case picture = @data.dig("media", "wixMedia", "image")
    when Hash then picture["id"]
    when String then Wix::RichContent.id_in(picture)
    end
  end
end
