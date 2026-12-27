# What search engines and social networks read about a page.
module SearchHelper
  # A page has one address, whatever follows the question mark or a slash at its end.
  def page_address(language = I18n.locale) = site_address(language, catalan(request.path).chomp("/").presence || "/")

  def site_address(language, path) = request.base_url + address_in(language, path)

  # What a link to the page shows, or nil: its poster, or else its first picture.
  def social_picture
    photo = [@record&.picture, *@edition&.shown_blocks&.flat_map(&:photos)].compact.find(&:ready?)
    URI.join(request.base_url, photo.address(:social)).to_s if photo
  end
end
