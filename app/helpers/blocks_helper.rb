module BlocksHelper
  def block_link(link) = Address.link_in(I18n.locale, link)

  def band_bar(band)
    case [band.bar, band.colour]
    in ["none", _] then "before:hidden wide:text-4xl"
    in ["red", _] then "uppercase before:bg-red"
    in [_, "yellow"] then "uppercase before:bg-black"
    else "uppercase before:bg-yellow"
    end
  end

  def picture_sizes(picture)
    widest = picture.tile? ? Block::Picture::PAGE_WIDTH : Block::Picture::WIDTHS.fetch(picture.size)
    on_page = "(min-width: 64rem) #{[widest, Block::Picture::PAGE_WIDTH / picture.across].min}px"
    beside = picture.across > 1
    case picture.size
    when "small" then "#{widest}px"
    when "medium" then "#{on_page}, (min-width: 24rem) #{widest}px, 90vw"
    else "#{on_page}, (min-width: 40rem) #{beside ? 50 : 100}vw, #{(beside && picture.columns.only_pictures?) ? 50 : 90}vw"
    end
  end

  # Three figures, because the Catalan of Rails would round 117 to 100.
  def file_size(file) = number_to_human_size(file.byte_size, precision: 3, significant: true)

  def block_fields(block, &) = fields("blocks[#{block.id}]", model: block, &)

  # The one that is chosen stays in the list, also when it cannot be in the mail any more.
  def activities_for_card(chosen)
    @_activities_to_choose ||= Block::ActivityCard.to_choose.includes(:current_editions).to_a
    [*@_activities_to_choose, chosen].compact.uniq.map { ["#{l it.starts_at.to_date, format: :short} · #{record_name it}", it.id] }
  end

  def announcements_for_card(chosen)
    @_announcements_to_choose ||= Block::AnnouncementCard.to_choose.includes(:current_editions).to_a
    [*@_announcements_to_choose, chosen].compact.uniq.map { ["#{record_name it} · #{it.organization}", it.id] }
  end
end
