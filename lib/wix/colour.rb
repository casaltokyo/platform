# A colour that somebody gave to words or to a button of the old site. Most came along with a paste. The red
# and the ochre of the Casal, and those close to them, were chosen.
class Wix::Colour
  def initialize(value)
    @red, @green, @blue = value.to_s.match(/\A#(\h{2})(\h{2})(\h{2})\z/)&.captures&.map(&:hex)
  end

  def red? = !!@red && @red >= 0xc0 && @green <= 0x50 && @blue <= 0x50
  def yellow? = !!@red && @red >= 0xc0 && @green.between?(0x80, 0xe0) && @blue <= 0x60
  def chosen? = red? || yellow?
end
