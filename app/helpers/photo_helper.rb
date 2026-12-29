module PhotoHelper
  # Phones with a fine screen have from about 2.6 points per pixel to 4. Some computers have 2.25, and two thirds of the
  # width would be too little for them.
  FINE_SCREEN = "(min-resolution: 2.5dppx)"

  # A photo for visitors. sizes says how wide the page shows it, as in the attribute of <img>: the
  # browser needs it to pick a file. eager is for the first picture of a page, which should not wait. detailed
  # is for a poster, because people enlarge its small letters with two fingers.
  # Writes nothing until the photo is ready. Load several with Photo.with_web_versions, and in a
  # public page with Photo.listed.with_web_versions.
  #
  #   photo_tag photo, sizes: "(min-width: 74rem) 380px, 90vw", class: "w-full"
  def photo_tag(photo, sizes: "100vw", eager: false, detailed: false, **)
    versions = photo.page_versions
    return if versions.empty?

    largest = versions.last
    language = description_language(photo)
    tag.img(src: (versions.find(&:medium?) || largest).address, srcset: versions.map { "#{it.address} #{it.width}w" }.join(", "), sizes: detailed ? sizes : with_fine_screens(sizes),
      width: largest.width, height: largest.height, alt: photo.description(language || I18n.locale).to_s, lang: (language unless language == I18n.locale),
      loading: ("lazy" unless eager), fetchpriority: ("high" if eager), decoding: "async", **)
  end

  # A picture needs about twice the width that the page gives to it, and a phone with three points per pixel takes three
  # times. It takes twice when the page says two thirds of the width.
  def with_fine_screens(sizes)
    fine = sizes.split(", ").map do |size|
      condition, _, width = size.rpartition(" ")
      "#{[FINE_SCREEN, condition.presence].compact.join(" and ")} #{width.sub(/[\d.]+/) { "%g" % (it.to_f * 2 / 3) }}"
    end
    [*fine, sizes].join(", ")
  end

  # Without a Japanese description a reader gets the Catalan one, said in Catalan. Nil when there is none.
  def description_language(photo) = [I18n.locale, I18n.default_locale].uniq.find { photo.description it }

  # A form field to choose photos, from the albums or by uploading them. The form sends their
  # identifiers in order. Read them back with Photo.chosen.
  #
  #   photo_picker form, :photo_ids, label: "Fotos"
  def photo_picker(form, attribute, label:, multiple: true)
    name = form.field_name(attribute, multiple:)
    render "gestio/photo_choices/picker", id: form.field_id(attribute), name:, label:, multiple:,
      photos: Photo.kept(form.object.public_send(attribute)).for_workspace
  end

  def photo_name(photo) = photo.description_ca || photo.original.filename.to_s
  def poster_in_words(photo) = (photo_name(photo) if photo)
end
