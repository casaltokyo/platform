xml.instruct!
xml.urlset xmlns: "http://www.sitemaps.org/schemas/sitemap/0.9", "xmlns:xhtml": "http://www.w3.org/1999/xhtml" do
  lists = I18n.available_locales.map { [it, nil] }
  pages = @records.map { |record| [record.path, record.live_editions.map { [it.language.to_sym, it.published_at] }.sort] }
  galleries = @with_gallery.map { |activity| [activity.gallery_path, activity.live_editions.map { [it.language.to_sym, nil] }.sort_by(&:first)] }

  [[posts_path, lists], *([[activities_path, lists], [calendar_path, lists], [programme_path, lists], [galleries_path, lists]] if part_on?(:activities)), *([[announcements_path, lists]] if part_on?(:community_page)), *pages, *galleries].each do |path, languages|
    languages.each do |language, changed_at|
      xml.url do
        xml.loc site_address(language, path)
        xml.lastmod changed_at.iso8601 if changed_at
        languages.each { |other, _| xml.xhtml :link, rel: "alternate", hreflang: other, href: site_address(other, path) } if languages.many?
      end
    end
  end
end
