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
      GoogleCalendar.ask
    end

    private

    def create_all
      album = Album.create!(name: "Dibuixos de prova", test_data: true)
      @photos = Array.new(8) { |number| album.photos.create!(picture: drawing(number), description_ca: "Dibuix de prova #{number + 1}", description_ja: "試し描き#{number + 1}") }
      home
      page "/qui-som", ca: ["Qui som?", "<p>Som un casal inventat per provar la web.</p><p>#{LONG}</p>"], ja: ["私たちについて", "<p>ウェブサイトを試すための架空の団体です。</p><p>#{LONG_JA}</p>"]
      page "/classes-de-catala", ca: ["Classes de català", [{kind: "text", body: "<p>#{LONG}</p>"}, {kind: "classes", shows: "packs"}, {kind: "classes", shows: "request"}]],
        ja: ["カタルーニャ語コース", [{kind: "text", body: "<p>#{LONG_JA}</p>"}, {kind: "classes", shows: "packs"}, {kind: "classes", shows: "request"}]]
      page "/patufets", ca: ["Patufets", EVERYTHING[:ca]]
      legal_texts
      people
      page "/avis-llarg", ca: ["Informació extraordinàriament detallada sobre l'electroencefalografista i les desproporcionadament llarguíssimes paraules catalanes", "<p>#{"Electroencefalografistes" * 4}</p>"]

      post "Calçotada de primavera", "春のカルソッツパーティー", 3.days.ago, ca: every_block("ca"), ja: every_block("ja"), author: "Anna Prova"
      post "Taller de cuina", nil, 10.days.ago, ca: "<p>#{LONG}</p>"
      post nil, "冬の映画の夕べ、カタルーニャの短編映画をみんなで観て感想を話し合う会のお知らせ", 20.days.ago, ja: "<p>#{LONG_JA}</p>"
      post "Una notícia que encara no toca", "これからのお知らせ", 30.days.from_now, ca: "<p>#{LONG}</p>", ja: "<p>#{LONG_JA}</p>"
      activities
      patufets
      expenses
      classes
      newsletter
      announcements
      budget_of_a_past_activity
      receipts_of_others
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

    def activities
      year = GrantYear.beginning_in(GrantYear.next_to_create)
      venue = Venue.create!(name_ca: "Sala del Parc", name_ja: "公園ホール", address: "〒000-0000 東京都見本区例町1-2-3", station_ca: "Reimachi, sortida nord", station_ja: "例町駅 北口",
        meeting_point_ca: "Ens trobem 10 minuts abans davant de la porta.", meeting_point_ja: "開始10分前に入口の前に集合してください。", test_data: true)
      series = Series.create!(name: "Castanyada", test_data: true)
      members = Member.current.first(2)
      common = {venue:, responsible: members.first, second_responsible: members.second}
      noon = Time.current.change(hour: 12)

      activity "Castanyada", "焼き栗の会", noon + 20.days, "details", rates: {adult: 3000, minor: 1500, infant: 0}, product: ["Davantal", "エプロン", 1200], poster: @photos[2], series:, places: 25, sign_up_opens_at: 2.days.ago,
        asks: %w[allergies children phone photos], pay_later: %w[cash transfer], **common
      activity "Taller de panellets", "パネレッツ教室", noon + 40.days, "details", rates: {adult: 2000}, poster: @photos[5], sign_up_opens_at: 10.days.from_now, places: 12, **common
      activity "Curs de català per a principiants", "カタルーニャ語入門コース", noon + 25.days, "details", kind_name: "course", ends_at: noon + 60.days, rates: {adult: 24_000}, sign_up_opens_at: 2.days.ago, places: 8, **common
      activity "Sopar de Nadal", "クリスマスディナー", noon + 70.days, "save_the_date", rates: {adult: 6000}, **common
      activity "Una sorpresa", nil, noon + 90.days, nil, kind_name: "free"
      activity "Reunió de la junta", nil, noon + 7.days, nil, kind_name: "internal"
      activity("Sortida al museu", "美術館見学", noon + 15.days, "details", kind_name: "free", needs_sign_up: false).cancel by: nil
      15.times { |number| activity "Passejada número #{15 - number}", "第#{15 - number}回の散歩", noon - (20 + 25 * number).days, "details", kind_name: "free", poster: @photos[number % 8] }
      raise "The standing activities are missing" unless year.standing_activities.many?
      manual series, members
    end

    # The term that goes on, with sessions of the past and of the future, and the one before.
    def patufets
      common = {kind_name: "session", asks: %w[allergies children phone photos], pay_later: %w[cash], venue: Venue.first, responsible: Member.current.first}
      now, before = [Date.current, 3.months.ago.to_date].map { |day| Term.create!(season: Term::SEASONS[(day.month - 1) / 3], year: day.year, test_data: true) }
      now.update! poster: @photos[3]
      [[now, "El cos i els castells", "体と人間の塔", 27, 4], [now, "L'escola", "学校", 55, 6], [now, "Un Nadal de colors", "色いろいろのクリスマス", -10, 7], [before, "Els animals", "どうぶつ", -80, 1]].each do |term, title, title_ja, days, photo|
        activity title, title_ja, (Time.current + days.days).change(hour: 10), "details", rates: {minor: 1500, infant: 1500}, term:, poster: @photos[photo], sign_up_opens_at: 90.days.ago, **common
      end
    end

    # The one that comes takes what it says, and two of its tasks are late.
    def manual(series, members)
      manual = Manual.create!(series:, notes: "El foc s'encén una hora abans.\nL'any passat van faltar guants.")
      [["Reservar el parc", 60, members.first, nil, "Per telèfon, al matí."], ["Demanar voluntaris", 30, members.last, nil, nil], ["Comprar les castanyes", 18, members.first, nil, "Les més grosses."], ["Encendre el foc", 0, nil, "Voluntaris", nil], ["Donar les gràcies i enviar les fotos", -2, nil, nil, nil]]
        .each { |name, days_before, responsible, role, details| manual.manual_tasks.create! name:, days_before:, responsible:, role:, details: }
      [["Parc", 8_000, 1, nil], ["Menjar i beure", 450, 40, "Per persona"], ["Material", nil, 1, nil]].each { |name, price, quantity, note| manual.budget_lines.create! name:, price:, quantity:, note: }
      [["Castanyes", 6, "kg", 40], ["Moniatos", 4.5, "kg", 40], ["Guants", 3, "parells", nil]].each { |name, quantity, unit, people| manual.shopping_items.create! name:, quantity:, unit:, people: }
      manual.suppliers.create! name: "Fruiteria de prova", supplies: "Castanyes i moniatos", phone: "03-0000-0000", link: "https://example.com", note: "Cal demanar-ho una setmana abans."
      manual.mail_texts.create! name: "Recordatori", days_before: 3, body_ca: "Ens veiem diumenge!\nPorta roba que es pugui embrutar.", body_ja: "日曜日にお会いしましょう。\n汚れてもよい服装でお越しください。"
      coming = series.last_activity
      coming.take coming.lacking(manual)
      last_time = activity "Castanyada", nil, 345.days.ago.change(hour: 12), "details", kind_name: "free", series:, responsible: members.first
      Recap.create! activity: last_time, adults: 31, minors: 9, infants: 4, report: "Vam torrar castanyes al parc i vam cantar cançons de tardor. " * 8, next_time: "Portar més guants.\nEncendre el foc una hora abans."
      activity "Taller de panellets de prova", nil, 2.days.ago.change(hour: 12), "details", kind_name: "free", responsible: members.first
      Recap.ask_for_missing
      Task.create! name: "Renovar el domini de prova", due_on: 3.days.from_now.to_date, test_data: true
    end

    def activity(title, title_ja, starts_at, phase, kind_name: "paid", ends_at: starts_at + 4.hours, rates: {}, product: nil, **)
      record = Activity.create!(kind_name:, starts_at:, ends_at:, test_data: true, **)
      rates.each { |category, price| record.rates.create! category:, price: }
      record.rates.create!(category: "product", name_ca: product[0], name_ja: product[1], price: product[2], stock: 10) if product
      record.save_draft("ca", seen: nil, by: nil, title:, blocks: [{kind: "text", body: "<p>#{LONG}</p>"}])
      write record.reload, "ja", title_ja, "<p>#{LONG_JA}</p>" if title_ja
      record.give_address
      record.enter(phase, by: nil) || raise(record.errors.full_messages.to_sentence) if phase
      record
    end

    def expenses
      member = Member.current.first or return
      castanyada = Activity.dated.where(kind_name: "free").where(ends_at: ..Time.current).order(:ends_at).last
      today = Date.current
      [
        ["Papereria de prova", "Gots i plats de paper", 1_100, today - 2.days, castanyada.id, "own_pocket", {number: "R-0042", tax_id: "T1234567890123", tax: 100, category: "material"}],
        ["Sala de prova", "Lloguer de l'aula", 8_000, today - 20.days, "adult_classes", "casal", {number: "2041", category: "venue", budget_line: "Lloguer d'aules"}],
        ["Forn de prova", "Panellets", 12_600, today - 40.days, castanyada.id, "own_pocket", {tax_id: "T9876543210987", tax: 933, category: "food", charged_to_grant: 10_000}],
        ["Hosting de prova", "Servidor de la web", 3_300, today.prev_year(1) + 60.days, "running", "casal", {category: "it", budget_line: "Web"}],
        ["Mercat de prova", "Castanyes", 4_500, today - 1.day, castanyada.id, "own_pocket", nil],
        ["Impremta de prova", "Cartells", 6_050, today - 5.days, "running", "casal", nil]
      ].each do |supplier, description, total, issued_on, activity_choice, payment_method, completed|
        expense = Expense.begin_with(receipt(supplier, description, total, issued_on), by: member)
        expense.update! test_data: true
        expense.submit(seen: expense.version, supplier:, description:, total:, issued_on:, activity_choice:, payment_method:) || raise(expense.errors.full_messages.to_sentence)
        expense.approve(by: member, seen: expense.version, **completed) || raise(expense.errors.full_messages.to_sentence) if completed
      end
      Expense.begin_with(receipt("Botiga de prova", "Tovallons", 660, today), by: member).update! test_data: true
    end

    def budget_of_a_past_activity
      expense = Expense.approved.where(category: "food").sole
      expense.activity.budget_lines.create! name: "Menjar", price: 10_000
      expense.activity.budget_lines.create! name: "Local", price: 5_000
      expense.correct(by: expense.submitted_by, seen: expense.version, budget_line: "Menjar") || raise(expense.errors.full_messages.to_sentence)
    end

    def receipts_of_others
      member = Member.current.first or return
      Reimbursement.pending.first.pay(seen: Reimbursement.pending.first.mark, paid_by: member, paid_on: Date.yesterday, payment_method: "transfer") || raise("The reimbursement was not paid")
      Expense.sent.where(payment_method: "own_pocket").first.then { it.approve(by: member, seen: it.version, number: "M-7") || raise(it.errors.full_messages.to_sentence) }
      entity = OutsideEntity.create!(name: "Grup català de prova", test_data: true)
      link = entity.personal_links.create!(task: OutsideEntity::LINK_TASK, person: "Dolors Inventada", added_by: member, expires_at: OutsideEntity.links_end_at, test_data: true)
      [["Llibreria de prova", "Contes en català", 5_400, 12], ["Sala de prova", "Lloguer d'una sala", 7_000, 6], ["Forn de prova", "Coca", 2_150, 3]].each_with_index do |(supplier, description, total, days), number|
        issued_on = days.days.ago.to_date
        expense = Expense.begin_with(receipt(supplier, description, total, issued_on), personal_link: link)
        expense.update! test_data: true
        expense.submit(seen: expense.version, supplier:, description:, total:, issued_on:, note: "Per a la trobada dels nens") || raise(expense.errors.full_messages.to_sentence)
        expense.approve(by: member, seen: expense.version, activity_choice: "running", number: "K-1") || raise(expense.errors.full_messages.to_sentence) if number == 0
        expense.refuse(by: member, seen: expense.version, reason: "No es llegeix el total. Pots fer una altra foto?") if number == 1
      end
    end

    def receipt(supplier, description, total, day)
      lines = ["REBUT DE PROVA", supplier, day.iso8601, "", "#{description}   #{total}", "", "TOTAL   #{total} JPY"].join("\n")
      text = Vips::Image.text(lines, dpi: 200, font: "monospace").invert
      picture = text.embed(60, 80, [text.width + 120, 700].max, text.height + 400, extend: :background, background: 255).copy(interpretation: :"b-w")
      uploaded picture.write_to_buffer(".jpg"), "rebut.jpg"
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

    def legal_texts
      LegalText.find_each do |text|
        %w[ja ca].each do |language|
          draft = text.newest_edition(language)
          filled = draft.blocks.sole.body.body.to_html.gsub(Edition::GAP) { text.gaps(draft).include?($1) ? "(#{$1})" : $& }
          write text, language, draft.title, filled
        end
        text.confirm_translation "ca", seen: text.newest_edition("ca").mark, source: text.newest_edition("ja").reading
      end
    end

    def people
      family = Family.create!(test_data: true)
      Contact.for("merce@example.com", name: "Mercè Prova", phone: "090-0000-0000", language: "ca", roles: %w[volunteer], family:, test_data: true)
      Contact.for("jordi@example.com", name: "Jordi Prova", language: "ja", family:, test_data: true)
      family.children.create!(name: "Pau Inventat", birth_date: "2021-02-28", allergies: "Cacauets", photos_allowed: true, test_data: true)
      family.children.create!(name: "Laia Inventada", birth_date: "2023-11-05", test_data: true)
      teacher = Contact.create!(name: "Roger Prova", phone: "03-0000-0000", roles: %w[teacher], test_data: true)
      Contact.for("roger@example.com", name: "Roger Prova", language: "ca", test_data: true)
      teacher.photo_refusals.create!(name: teacher.name, source: "message", test_data: true)
      PhotoRefusal.create!(name: "Núria Prova", email_address: "nuria@example.com", source: "photo_page", test_data: true)
      questions = Consent.missing(:data_abroad, language: "ca")
      Consent.give Contact.for("merce@example.com"), questions, answer: Consent.read_in(questions), form: "sign_up"
      read = Consent.question(:newsletter, language: "ca").to_consent
      Contact.for("merce@example.com").subscribe %w[general patufets], source: :site, **read
      Contact.for("roger@example.com").tap { |reader| reader.subscribe %w[general classes], source: :site, **read }.leave_newsletter because: :asked, subjects: %w[classes]
      Subscription.update_all test_data: true
    end

    def announcements
      [["Cor Inventat", "Concert de primavera", "春のコンサート", 20], ["Llibreters de Prova", "Fira del llibre", "ブックフェア", 45]].each do |organization, title, title_ja, days|
        record = Announcement.create!(organization:, link: "https://example.com", ends_on: days.days.from_now, test_data: true)
        {"ca" => [title, LONG], "ja" => [title_ja, LONG_JA]}.each { |language, (name, words)| write record, language, name, "<p>#{words}</p>" }
        record.update! approved_at: Time.current
      end
      request = Announcement::Request.new(given_name: "Roger", family_name: "Prova", email_address: "roger@example.com", organization: "Castellers de Prova", title: "Assaig obert", body: LONG,
        link: "https://example.com/assaig", ends_on: 30.days.from_now, language: "ca")
      questions = Consent.missing(:data_abroad, language: "ca")
      request.send_in(known: nil, questions:, answer: Consent.read_in(questions)) || raise(request.errors.full_messages.to_sentence)
    end

    def classes
      [["Paquet de 5 classes particulars", "個人レッスン5回パック", 5, 20_000], ["Paquet de 10 classes particulars", "個人レッスン10回パック", 10, 40_000], ["Paquet de 5 classes en grup", "グループレッスン5回パック", 5, 15_000], ["Paquet de 10 classes en grup", "グループレッスン10回パック", 10, 30_000]]
        .each { |name_ca, name_ja, lesson_count, price| PackOffer.create! name_ca:, name_ja:, lesson_count:, price:, test_data: true }
      pupil = Contact.for("elna@example.com", name: "Elna Prova", language: "ca", roles: %w[pupil], test_data: true)
      Conversation.begin_with "Quina classe vols fer: Particular\nNivell de català: A2\nQuins dies i hores et van bé: Dimarts a partir de les 19:00", subject: I18n.t("class_requests.subject", locale: :ca), contact: pupil, email_address: pupil.email_address, name: pupil.name,
        language: "ca", test_data: true
      teacher = Contact.in_order.find { it.roles == %w[teacher] }
      LessonPack.of(PackOffer.find_by!(price: 40_000), contact: pupil, teacher:, language: "ca", test_data: true).save!
      paid = LessonPack.of(PackOffer.find_by!(price: 20_000), contact: pupil, teacher:, language: "ca", test_data: true)
      paid.update! state: "paid", paid_at: Time.current, activity: GrantYear.covering(Date.current).standing_activities.find_by!(purpose: "adult_classes")
      2.times { paid.lessons.create! given_on: Date.current }
    end

    def newsletter
      issue = NewsletterIssue.create!(test_data: true)
      {"ca" => ["Butlletí de prova", LONG], "ja" => ["お試しのニュースレター", LONG_JA]}.each do |language, (title, words)|
        blocks = issue.first_blocks(language).map { it.merge(body: it[:body]&.gsub(Edition::GAP) { words }).compact }
        write issue, language, title, [{kind: "text", body: "<p>#{words}</p>"}, *blocks, {kind: "picture", photo_id: @photos.first.id}, {kind: "button", label: (language == "ca") ? "Mira la web" : "ウェブサイトを見る", link: "/blog", colour: "yellow"}]
      end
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
