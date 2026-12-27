class InventedContent
  LONG = "Una tarda per cuinar plegats, fer cua per a la salsa i acabar amb els dits bruts. Porta un davantal, gana i, si en tens, una mica de paciència: les brases van al seu ritme."
  LONG_JA = "みんなで料理をして、ソースを分け合い、最後は手を真っ黒にして楽しむ午後です。エプロンとお腹を空かせてお越しください。炭火にはその日のペースがあります。"

  EVERYTHING = {
    ca: <<~HTML,
      <p>#{LONG}</p>
      <h2>Programa</h2>
      <ul><li>12:00 Encenem el foc</li><li>13:00 <strong>Dinar</strong></li><li>15:00 <em>Sobretaula</em> i jocs</li></ul>
      <h3>Què cal portar</h3>
      <ol><li>Davantal</li><li>Tovalló</li></ol>
      <blockquote>Qui no s'embruta, no ha menjat calçots.</blockquote>
      <figure class="lexxy-content__table-wrapper"><table><tbody><tr><th><p>Qui</p></th><th><p>Preu</p></th></tr><tr><td><p>Adults</p></td><td><p>5.000 ¥</p></td></tr><tr><td><p>De 6 a 17 anys</p></td><td><p>2.500 ¥</p></td></tr></tbody></table></figure>
      <hr>
      <p>Tens cap dubte? Mira <a href="/qui-som">qui som</a> o escriu a <a href="mailto:hola@example.com">hola@example.com</a>.</p>
    HTML
    ja: <<~HTML
      <p>#{LONG_JA}</p>
      <h2>プログラム</h2>
      <ul><li>12:00 火をおこします</li><li>13:00 <strong>昼食</strong></li><li>15:00 食後のひとときとゲーム</li></ul>
      <h3>持ち物</h3>
      <ol><li>エプロン</li><li>ナプキン</li></ol>
      <blockquote>手が汚れないうちは、カルソッツを食べたとは言えない。</blockquote>
      <figure class="lexxy-content__table-wrapper"><table><tbody><tr><th><p>対象</p></th><th><p>料金</p></th></tr><tr><td><p>大人</p></td><td><p>5,000円</p></td></tr><tr><td><p>6歳から17歳</p></td><td><p>2,500円</p></td></tr></tbody></table></figure>
      <hr>
      <p>ご質問は <a href="mailto:hola@example.com">hola@example.com</a> までお送りください。</p>
    HTML
  }

  class << self
    def create
      EdgePurge.once_for_everything { Post.transaction { create_all } }
    end

    private

    def create_all
      album = Album.create!(name: "Dibuixos de prova", test_data: true)
      @photos = Array.new(8) { |number| album.photos.create!(picture: drawing(number), description_ca: "Dibuix de prova #{number + 1}", description_ja: "試し描き#{number + 1}") }
      home
      page "/qui-som", ca: ["Qui som?", "<p>Som un casal inventat per provar la web.</p><p>#{LONG}</p>"], ja: ["私たちについて", "<p>ウェブサイトを試すための架空の団体です。</p><p>#{LONG_JA}</p>"]
      page "/classes-de-catala", ca: ["Classes de català", "<p>#{LONG}</p>"], ja: ["カタルーニャ語コース", "<p>#{LONG_JA}</p>"]
      page "/patufets", ca: ["Patufets", EVERYTHING[:ca]]
      page "/avis-llarg", ca: ["Informació extraordinàriament detallada sobre l'electroencefalografista i les desproporcionadament llarguíssimes paraules catalanes", "<p>#{"Electroencefalografistes" * 4}</p>"]

      post "Calçotada de primavera", "春のカルソッツパーティー", 3.days.ago, ca: every_block("ca"), ja: every_block("ja"), author: "Anna Prova"
      post "Taller de cuina", nil, 10.days.ago, ca: "<p>#{LONG}</p>"
      post nil, "冬の映画の夕べ、カタルーニャの短編映画をみんなで観て感想を話し合う会のお知らせ", 20.days.ago, ja: "<p>#{LONG_JA}</p>"
      post "Una notícia que encara no toca", "これからのお知らせ", 30.days.from_now, ca: "<p>#{LONG}</p>", ja: "<p>#{LONG_JA}</p>"
      # The first ones have a poster.
      Post.order(published_at: :desc).limit(4).zip(@photos) { |record, photo| record.update! poster: photo }
      25.times { |number| post "Trobada número #{25 - number}", "第#{25 - number}回の集まり", (30 + 14 * number).days.ago, ca: "<p>#{LONG}</p>", ja: "<p>#{LONG_JA}</p>" }
    end

    def home
      record = Page.home.sole
      Edition::LANGUAGES.each do |language|
        content = FirstContent.home(language)
        photos = @photos.cycle
        write record, language, content[:title], complete(content[:blocks]) { photos.next }
      end
    end

    # With a photo for each picture, and nothing hidden.
    def complete(blocks, &photo)
      blocks.map do |block|
        block.merge(hidden: false, columns: block.fetch(:columns, []).map { complete it, &photo }, **((block[:kind] == "picture") ? {photo_id: photo.call.id, link: "/blog"} : {}))
      end
    end

    def every_block(language)
      words = {"ca" => ["Una tarda de foc", "Apunta-t'hi", "El programa en PDF", "Què cal saber"], "ja" => ["炭火の午後", "申し込む", "プログラム（PDF）", "知っておきたいこと"]}.fetch(language)
      [{kind: "text", body: EVERYTHING[language.to_sym]}, {kind: "picture", photo_id: @photos[0].id, caption: words[0]}, {kind: "gallery", photo_ids: @photos.map(&:id)},
        {kind: "file", site_file_id: programme.id, label: words[2]}, {kind: "video", link: "https://vimeo.com/1", caption: words[0]}, {kind: "button", label: words[1], link: "/blog", colour: "black"},
        {kind: "columns", count: "2", columns: [[{kind: "text", body: "<p>#{(language == "ja") ? LONG_JA : LONG}</p>"}], [{kind: "picture", photo_id: @photos[1].id, caption: words[0], link: "/blog"}]]},
        {kind: "band", title: words[3], colour: "burgundy", columns: [[{kind: "text", body: "<p>#{(language == "ca") ? LONG : LONG_JA}</p>"}, {kind: "button", label: words[1], link: "/blog", colour: "yellow"}]]},
        {kind: "list", source: "posts", count: "4"}]
    end

    def programme
      @_programme ||= begin
        content = "%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj 2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj 3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 300 200]>>endobj trailer<</Root 1 0 R>>\n%%EOF"
        SiteFile.create!(upload: uploaded(content, "programa.pdf"), test_data: true)
      end
    end

    # A sky, a hill and a sun, each time of other colours and in another shape.
    def drawing(number)
      width, height = [[1600, 1200], [1200, 1600], [1500, 1500]][number % 3]
      sky, hill = [[120, 170, 220], [250, 190, 110], [150, 120, 190], [230, 130, 130]][number % 4], [[60, 120, 70], [120, 60, 60], [40, 70, 120]][number % 3]
      picture = Vips::Image.black(width, height, bands: 3).draw_rect(sky, 0, 0, width, height, fill: true)
        .draw_circle([255, 225, 120], width * (2 + number) / 12, height / 4, height / 10, fill: true)
        .draw_circle(hill, width / 2, height * 7 / 5, height * 4 / 5, fill: true).copy(interpretation: :srgb)
      uploaded picture.write_to_buffer(".jpg"), "dibuix-#{number + 1}.jpg"
    end

    def uploaded(content, filename)
      ActionDispatch::Http::UploadedFile.new(tempfile: Tempfile.create(filename, binmode: true, anonymous: false).tap { it << content }.tap(&:rewind), filename:)
    end

    def page(path, **texts)
      record = Page.create!(test_data: true)
      texts.each { |language, (title, body)| write record, language, title, body }
      record.move_to(path) || raise(record.errors.full_messages.to_sentence)
    end

    def post(title, title_ja, time, author: nil, **texts)
      record = Post.create!(test_data: true, published_at: time, author:)
      texts.each { |language, body| write record, language, (language == :ca) ? title : title_ja, body }
      record.move_to(record.suggested_path) || raise(record.errors.full_messages.to_sentence)
    end

    def write(record, language, title, body)
      blocks = body.is_a?(String) ? [{kind: "text", body:}] : body
      record.save_draft(language, seen: record.newest_edition(language)&.mark, by: nil, title:, blocks:).publish(by: nil) || raise("#{title} was not published")
      record.current_editions.reset
    end
  end
end
