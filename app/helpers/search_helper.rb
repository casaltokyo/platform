# What search engines and social networks read about a page.
module SearchHelper
  # A page has one address, whatever follows the question mark.
  def page_address(language = I18n.locale) = site_address(language, catalan_path)

  def site_address(language, path) = request.base_url + address_in(language, path)

  # What a link to the page shows, or nil: the first of a gallery, its poster, or else its first picture.
  def social_picture
    photo = @cover || [(@record.picture if @record&.picture&.ready?), *@edition&.shown_blocks&.flat_map(&:ready_photos)].compact.first
    URI.join(request.base_url, photo.address(:social)).to_s if photo
  end
end
