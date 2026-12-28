# A video of our own, or one of YouTube or Vimeo. Those two get nothing about a visitor until the
# button to play is pressed.
class Block::Video < Block
  FIELDS = %i[site_file_id link caption]
  YOUTUBE = %r{\Ahttps?://(?:(?:www\.|m\.)?youtube(?:-nocookie)?\.com/(?:watch\?(?:[^#]*&)?v=|shorts/|embed/|live/)|youtu\.be/)([\w-]{11})(?![\w-])}
  VIMEO = %r{\Ahttps?://(?:www\.|player\.)?vimeo\.com/(?:video/)?(\d+)(?:/(\h+)|\?(?:[^#]*&)?h=(\h+))?}

  self.worded = %i[caption]

  setting :site_file_id, :caption
  link_setting

  validate -> { errors.add :link, I18n.t("gestio.refusals.video") }, on: :publication, if: -> { link && !left_out? && !player && errors.empty? }

  # It starts at once, because the visitor has pressed play already.
  def player
    case link
    when YOUTUBE then "https://www.youtube-nocookie.com/embed/#{$1}?autoplay=1"
    when VIMEO then "https://player.vimeo.com/video/#{$1}?#{{autoplay: 1, dnt: 1, h: $2 || $3}.compact.to_query}"
    end
  end

  def host = link[YOUTUBE] ? "YouTube" : "Vimeo"

  # What names it for PhotoCheck, which is asked before the text is published.
  def source = site_file_id || link
  def photographed = nothing_to_show? ? [] : [self]

  # The one place that says whether visitors get a video.
  def nothing_to_show? = site_file.nil? && !player
end
