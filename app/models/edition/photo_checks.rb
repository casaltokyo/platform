# Before a text shows a photo or a video of an activity, a member looks for those who do not want to appear.
module Edition::PhotoChecks
  # What visitors see already is not asked again for each change of the words, unless again is given. Those of a page
  # that nobody can open yet see nothing.
  def missing_photo_checks(again: false)
    # Through scope, so that the owner does not remember the texts of before this one is published.
    seen = (again || unseen?) ? [] : owner.live_editions.scope.flat_map(&:photographed).map { PhotoCheck.key_of it }
    PhotoCheck.missing(photographed.reject { PhotoCheck.key_of(it).in? seen }, activity: owner.activity_photographed)
  end

  def photographed = [*blocks.reject(&:left_out?).flat_map(&:photographed), *poster_of_gallery].uniq { PhotoCheck.key_of it }

  private

  def unseen? = owner.is_a?(Addressed) && !owner.visible?

  # A copy of a post brings its poster without asking.
  def poster_of_gallery = (owner.poster if owner.is_a?(HasPoster) && owner.poster&.activity)

  # An import has nobody to ask, and holds back the photos that it brings.
  def people_looked_for?(by)
    return true if by.nil? || missing_photo_checks.none?

    errors.add :base, :people
    false
  end
end
