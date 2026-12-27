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
      home
      page "/qui-som", ca: ["Qui som?", "<p>Som un casal inventat per provar la web.</p><p>#{LONG}</p>"], ja: ["私たちについて", "<p>ウェブサイトを試すための架空の団体です。</p><p>#{LONG_JA}</p>"]
      page "/classes-de-catala", ca: ["Classes de català", "<p>#{LONG}</p>"], ja: ["カタルーニャ語コース", "<p>#{LONG_JA}</p>"]
      page "/patufets", ca: ["Patufets", EVERYTHING[:ca]]
      page "/avis-llarg", ca: ["Informació extraordinàriament detallada sobre l'electroencefalografista i les desproporcionadament llarguíssimes paraules catalanes", "<p>#{"Electroencefalografistes" * 4}</p>"]

      post "Calçotada de primavera", "春のカルソッツパーティー", 3.days.ago, ca: EVERYTHING[:ca], ja: EVERYTHING[:ja], author: "Anna Prova"
      post "Taller de cuina", nil, 10.days.ago, ca: "<p>#{LONG}</p>"
      post nil, "冬の映画の夕べ、カタルーニャの短編映画をみんなで観て感想を話し合う会のお知らせ", 20.days.ago, ja: "<p>#{LONG_JA}</p>"
      post "Una notícia que encara no toca", "これからのお知らせ", 30.days.from_now, ca: "<p>#{LONG}</p>", ja: "<p>#{LONG_JA}</p>"
      25.times { |number| post "Trobada número #{25 - number}", "第#{25 - number}回の集まり", (30 + 14 * number).days.ago, ca: "<p>#{LONG}</p>", ja: "<p>#{LONG_JA}</p>" }
    end

    def home
      record = Page.home.sole
      {ca: "<p>#{LONG}</p>", ja: "<p>#{LONG_JA}</p>"}.each { |language, body| write record, language, record.live_edition(language).title, body }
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
      record.save_draft(language, seen: record.newest_edition(language)&.mark, by: nil, title:, blocks: [{kind: "text", body:}]).publish(by: nil)
      record.current_editions.reset
    end
  end
end
