class Block::Text < Block
  FIELDS = %i[body]

  def html = SafeText.clean(body.body&.to_html)
  def copy_to(edition, **) = super.tap { it.body = body.body&.to_html }
  def nothing_to_show? = body.blank? && !body.body&.to_html.to_s.match?(/<(hr|table)\b/)
end
