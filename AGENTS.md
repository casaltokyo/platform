# Working on the Casal platform

## What never goes in

This repository becomes public with its whole history. Write every file, commit message, branch name and pull request as if it were public today. Never put in:

- personal data: a real name, email address, phone number, photo or message of anybody;
- secrets, in any form;
- where it runs: server names, addresses, ports, paths, or paths on your own machine;
- documents of the board, or anything exported from the old site;
- the name of any other project of the maintainers.

Test data uses invented people at `example.com`. `bin/privacy_check` refuses most mistakes, but not all of them. When it refuses something, take it out. Never use `--no-verify`. When CI refuses the text of a pull request, correct it, then close and reopen the pull request: a run that is repeated reads the old text. An address or number that is public on purpose goes in `config/privacy_allowlist.yml`.

**Do not decrypt the credentials, a reviewer neither**, nor print `config/master.key` or an environment variable that holds a secret. What a command prints goes to the service that runs the assistant, and a key that was printed has to be replaced. `bin/service_key` says which keys are there and which are missing. To see whether one works, call its gateway.

| When | What is checked |
|---|---|
| Before a commit | The files in it, and its message |
| Before a push | The messages and files of the commits that leave, and the templates of `app`. A push to `main` is refused |
| Before you create or edit a pull request or a comment | You run it: `printf '%s\n\n%s\n' "$title" "$body" \| bin/privacy_check --text` |
| In CI | Every tracked file, the commits and the text of the pull request, also after an edit, the message of a merge, and the history for secrets |

The private list of names is a file outside the repository, one name per line. Its path is in `CASAL_PRIVATE_NAMES`, or in git config: `git config casal.privateNames <path>`. In CI it is the secret `PRIVATE_NAMES`. Without it, the check says that the names were not checked: a maintainer then runs `bin/privacy_check`, `bin/privacy_check --commits origin/main..HEAD` and the check of the pull request's text before merging.

## Commands

| Command | What it does |
|---|---|
| `bin/setup` | Gems, git hooks, database, server |
| `bin/dev` | Server and Tailwind |
| `bin/ci` | Everything a pull request needs. The steps are in `config/ci.rb`: the tests run only when the short checks before them passed |
| `bin/rails test`, `bin/rails test:system` | Tests; browser tests in headless Chrome |
| `bin/standardrb --fix` | Ruby style |
| `bin/herb analyze app` | Checks the templates |
| `bin/rails wording:page` | A page with every sentence that visitors read, in Catalan and English |
| `bin/service_key NAME` | Asks for the key of an outside service and puts it in the credentials |

`main` changes only through a pull request with green checks. While the repository is private, the tests of CI do not run on a draft, only its privacy checks: run `bin/ci` yourself, and mark the pull request ready when it is finished. GitHub shows such a skipped `ci` as passed, so look for one that ran before you merge. A merge is not tested again when `main` has not changed since its pull request passed, within a day.

## Decisions that bind

- **One Rails application** on SQLite, with Solid Queue in the web process, Propshaft, importmap, Turbo, Stimulus, Tailwind 4, and Minitest with fixtures. There is no Node build.
- **Every table has a UUIDv7 key in a string column.** Only the tables of Solid Queue and Solid Cache keep their own keys. Never use `:uuid` on SQLite: it empties `db/schema.rb` without an error.
  - Write `type: :string` in every hand-written `t.references` and every `*_id` column, also in the migrations of gems. SQLite stores a UUID in an integer column as a wrong number and does not complain.
  - Use a join model with its own key, never `create_join_table`.
  - `insert_all` and `upsert_all` skip callbacks: give each row `id: SecureRandom.uuid_v7(extra_timestamp_bits: 12)`.
  - Public addresses show readable names, never an id. A link that grants something carries a separate secret.
- **Three families of controllers.** `Public` holds the pages that Cloudflare stores. `Open` holds forms, payment and personal links. `Gestio` is the board's workspace. Every response of a controller is `no-store` unless a `Public` one, or the one of the public files, says otherwise. The files of `public/` are no controller's: `config/application.rb` says for how long they are kept.
- **An outside service sits behind one class in `app/gateways/`**, with a fake for development and tests. No test calls a real service.
- **What must happen is a row in the main database with a state, and a job only carries it out.** The job queue is another file, so a save and its job are not one transaction.
- **Files are private by default, and all of them are on the server's disk.** A public file names its store. R2 holds a second copy of both kinds in a bucket that must never get a public address: whoever opened it could read receipts and originals. Active Storage's own addresses are off, because anybody with the link could open them: a controller that checks who asks serves a private file.
- **AI writes proposals.** Nothing it writes is content until a person accepts it.
- **There are no passwords.** People sign in by email or with a passkey.
- **The site speaks Catalan and Japanese**, and every text a visitor sees exists in both. The workspace is in Catalan.
- **The server refuses to start without a database.** An empty one would replace the good copies. Only the workflow `first_boot.yml` creates it.
- **`config/deploy.yml` names no host, port or path of the server.** They come from the environment of the deploy.

## What the parts share

**Switching a part on and off.** `Part::KEYS` is the whole list of parts, each with the keys it needs. `Part.on?(:newsletter)` asks, and the board switches them in the workspace.
- In a routes file, `part(:newsletter) { ... }` holds the public addresses of the part. While it is off they answer "not found". Workspace routes and hooks stay outside the block: the board prepares a part before it is on, and a payment can still arrive after it is off.
- A link to a part sits behind `part_on?(:newsletter)`.
- A part stays off while a key is missing, and the workspace names the key. The server refuses to start when a part is on and its key is gone. The console, `db:prepare` and `assets:precompile` work without keys.
- In tests every part is on, from `test/fixtures/parts.yml`. In development `bin/rails db:seed` switches them all on.

**Public pages.** A controller under `Public` inherits from `Public::BaseController`. Its pages are stored at Cloudflare for a day, the same for everybody: no session, no cookie, no form token, no name of who is signed in, no "2 days ago". A form comes into such a page in a lazy Turbo Frame from an `Open` address, because it needs a token, with a normal link inside for browsers without JavaScript. Only a form that is `SpamGuarded` and does not depend on who is signed in sits in the page itself. Redirects, errors and answers to a Turbo Frame are never stored. The walk in `test/integration/edge_cache_test.rb` visits every address: a route with a parameter, also one that it can do without, needs an example in its `SAMPLES`, what a page reads only with a query (`?page=2`) is not seen, and each table that a page reads needs fixtures.

**What a public page shows must purge it.** A model that a public page reads includes `PubliclyShown` and picks two letters, except `fi`: `shown_as "po"`, or `shown_on_every_page`. A test fails when a page reads any other model, or several records without `listed`, also with `pluck` or `count`. A list of records found by `id` and one more condition counts as several. The test does not see a piece that is read without its owner, a second table after a comma in SQL written by hand, nor what comes out of `Rails.cache`: do none of the three in a public page.
- Several records, or the first of an order, are read through `Post.listed`, so that an empty list is purged too by its first record.
- A model shown only as a piece of another overrides `edge_tags` with those of that one, and has no `shown_as`.
- `update_all`, `insert_all`, `delete_all` and `touch` (also the one of a rich text or an attached file that changes) purge nothing: follow them with `EdgePurge.ask(tags)`. An import runs in `EdgePurge.once_for_everything { ... }`.
- What the clock changes asks with `EdgePurge.ask_at(time, tags)`, written before that time.
- Requests leave at most 4 times a minute, and once more for what the clock changes. An edit normally shows within 15 seconds, and a second purge follows about 30 seconds later.
- A file has a tag of its own and `fi-all`, and not the tag of the pages, so a deploy or a new menu leaves the photos stored. More than 400 tags of files become one purge of all the files.
- `config/edge.yml` holds the settings and rules of Cloudflare. The workflow `deploy.yml` sends them and replaces all the cache rules of the zone, so no other application or environment can have its own there, and `bin/rails edge:verify` checks the live site.

**Search engines and social networks.** The layout writes the title, description, canonical address, translations and picture of every `Public` page. A controller whose addresses do not all exist in both languages overrides `languages_here`, and a record with a photo of its own overrides `picture`. `/sitemap.xml` lists every record of `RecordWithTexts::KINDS` that visitors can open: add to it a page that has no record. Nothing at the first address of `APP_HOSTS` is listed, so test with `Rails.configuration.x.site_hosts`.

**The look.** Pages for visitors use the layout `application`; the workspace uses `gestio`. The colours, `heading`, `button`, `button-quiet` and `field` are in `app/assets/tailwind/application.css`. Text on yellow is black. The menu, the footer and the social links are `MenuEntry` records that the board changes: one whose page cannot be seen yet shows without a link. A new site begins with `config/first_content.yml`, written once by `db:prepare`. The pages in `public/` repeat that first menu by hand, and a test compares them. Write dates with `l`, such as `l(date, format: :short)`, never with `strftime`.

**Texts, blocks and addresses.** A text with editions belongs to a record that includes `Editioned`. A record with its own public page also includes `Addressed` (and `PubliclyShown` first).
- An `Edition` is one language: `draft`, `live` or `archived`. `record.save_draft("ca", seen: record.newest_edition("ca")&.mark, by: member, title:, blocks: [{kind: "text", body: html}])` writes the draft, and `edition.publish(by:)` makes it live and archives the one before. `seen` is what the writer had read: if somebody saved since, it raises `Edition::Conflict`.
- What was published never changes, so another record can point at an edition by its id: a consent at the text that was accepted. Do not delete an owner whose editions something points at.
- Visitors get `record.edition_for(language)`, which can be in the other language: a page of `AtAddress` renders `public/editions/other_language`, which says so and asks not to be listed. A page of lists loads `live_editions`, the workspace `current_editions`.
- A translation has a `source`. `outdated?` compares it with the newest text of that language, draft or live. Saving the translation does not end that, and `record.confirm_translation("ja", seen: translation.mark, source: source.reading)` does, with the reading of the text that somebody compared.
- A new kind of block is a class in `app/models/block/` with its `FIELDS`, those of them that hold words in `self.worded`, which are the ones that a translation changes, its name in `Block::KINDS` and under `gestio.blocks.kinds` and `gestio.blocks.add_kind`, a view in `app/views/blocks/` and one in `app/views/gestio/blocks/`, which sends every one of its `FIELDS`, also an empty one: a save that lacks one is refused. `setting :caption`, `link_setting` and `one_of :colour, COLOURS` keep a field without a new column. Give the page `about` of the fixtures one of its kind. HTML that somebody wrote is shown only through `SafeText.clean`.
- A block that holds others says which with `self.holds`, and in how many lists with `self.places`: more are refused. An import writes them in `columns:`, a list for each place: `{kind: "band", title: "Voluntaris", colour: "navy", columns: [[{kind: "text", body: html}]]}`. Who appears in a photo or a video is asked by `PhotoCheck`, through what `photographed` of the block gives.
- A file or a video that visitors open is a `SiteFile`: `SiteFile.create!(upload: file)`, and blocks point at it with `site_file_id`. `address` is where they open it.
- An `Addressed` record defines `shown_since`, and its table has `hidden_at`. One with a route of its own says `shown_by "public/posts#show", under: "/blog"`, and its controller includes `AtAddress`. `record.move_to("/blog/x")` changes its address, and the old one redirects if the record was ever published. `Address` holds the old addresses too: `kind: "wix"`, with an `owner`, or a `place` such as `/blog` when no record has that page. An address that a later part needs goes in `Address::RESERVED` until its route exists.
- `config/legacy_addresses.tsv` says where each address of the old site leads. `LegacyAddresses.new.write` makes their `Address` rows at each start of the server, and after an import: one whose page does not exist yet waits, and `bin/rails old_site:addresses` names those. An old address with a person's name stays out of the file: write it as an `Address` with its post. `/so/*` is everything below `/so/`.
- `Wix::RichContent` turns a text of the old site into blocks. It stops with the name of the text at anything it does not know, and when the words before and after are not the same, or the pictures, galleries, videos or files not as many. `notes` says what a person has to look at, such as a link that led nowhere.
- `bin/rails "old_site:import[folder]"` brings the files, posts and activities of the old site, and the pages that somebody wrote in files of that folder (`Wix::Folder`, outside the repository). `docs/old_site.md` has the command for the server, where the folder arrives as a tar. It writes all the texts or none, and prints counts. An address of the folder's list whose page does not exist yet waits for the next import, and `old_site:addresses` does not name it. Without a key, in development, it brings an invented site.
  - The first import publishes. A later one leaves drafts: what is public stays until somebody publishes. When a text changed in both places ours stays, and a member chooses under "La web antiga".
  - Every original is an `ArchivedFile`, private for ever. A `Photo` shares its file, unless one of `files/` in the folder takes its place. The files and photos stay when the texts stop, so the next import goes on from there.
  - The photos of galleries come held back, and so does every photo of a later import, until a member looks through its album at `/gestio/fotos-per-mirar` (`album.look_through(shown:, refused:)`). A text keeps the identifiers of photos that wait, and shows them once they are released.
  - What the site cannot take, such as a video over the limit, is replaced by one in `files/` of the folder. The limit does not change.
  - A file that a text shows is lost when no list of the old site has it, the old site refuses it, and neither the folder nor an earlier import has it. The text comes without it (`OldText#leave_out`), with a note for a person. One that is in the list and does not come stops the import.
  - `ImportedRecord` holds the source, the identifier there and the record here. A model that an import brings includes `Importable`, and what is deleted here does not come back. An old text finds its photo by a row with the identifier of the old site, which is written before the text.
  - A post or activity whose old address leads to a page that is not of its kind stays there: so do the demonstration posts. Two with one new address and two languages are one record.
  - **Nothing leaves while an import runs**, except the copies of the files to R2. A photo that does not wait also gets its sizes. Whoever adds work that starts when a record is saved looks first at `EdgeTags.importing`, and at `finished?` for an activity. A test of the importer, with texts without files, fails when a new row of a `Claimable` model, a job or a call to a service appears, except for the calendars, which are asked for once at the end.
- In the workspace, write `gestio/<records>/_settings_fields` with the fields besides the address, name them and `:path` in `has_settings` of the model (see below), add the class to `RecordWithTexts::KINDS`, use the concern `:with_texts` in the routes, and inherit from `Gestio::RecordsController`, with `model`, `in_order`, and `fields` for what `_settings_fields` sends.
- A kind of record whose pages have a part of their own overrides `self.on_site?` and is asked for in `MenuEntry#kind_on_site?`, and one that can be without a page overrides `has_page?`, and also `publishable?` when a form or a mail shows its text. A view `_above_texts` or `_duplicate` in `gestio/<records>/` adds to the editor or replaces its button, `_saved` adds to the answer of a save, and `self.asked_to_duplicate` names what that second one sends.
- `/esborrany` shows the draft to a member, or to whoever has a personal link of the task `preview`. A new kind of record with a page needs its own route in `config/routes/previews.rb`, called `<record>_preview`.
- After `update_all` or an import, call `MenuEntry.refresh(path)`: an entry remembers since when its page can be opened.

**What the old site has about people.** `bin/rails "old_site:import_private[folder]"` runs after the texts. `Wix::Private::Importer` reads all the lists, compares each with the number that Wix gives, and writes everything in one transaction. Each step is a class in `lib/wix/private/`.
- Its output and its errors hold only counts and numbers of rows, and the numbers of the orders that somebody has to write in `orders_without_payment.txt`. `each_numbered` turns any error into one without its message, because a message can quote a name.
- A permission only goes down. Who left, complained or has a dead address on either side has no current `Subscription`, and whoever has a row here, also one that they left, gets none from an import.
- An address opens what its contact has, so an import takes only the one that Wix calls the main one of each person, and none when it names none. Any other that somebody wrote is counted, and a member adds it.
- Nothing leaves, with every part on: rows are written without the methods that tell somebody (`confirm`, `begin_with`, `Subscription.create!`). `assert_nothing_leaves` of `test/support/private_lists.rb` checks it, so give it your step too.
- The money comes from the list of payments, and the orders only say what it was for. `Payment::OLD_SITE` is a card that was charged there through Square, so giving it back is a task, as with `SQUARE`. What was paid there by hand is `cash`, without a `received_by`.
- What was sold and is no booking is a `PastSale`. A `payable` has `name_for_board` and `label`, and only one that is `Payable` can give money back here: `payment.can_give_back?` asks for that.
- `ImportedRecord` has the row `contact <id>`, `order <id>`, `payment <id>` and so on. Two contacts that are joined keep both rows.
- `Wix::Table` reads a sheet that somebody saved as text with tabs, by the names of its columns.

**The sheets of the board.** `old_site:import_activities` and `old_site:import_expenses` read files with tabs that somebody prepares (`Sheets::Activities`, `Sheets::Expenses`, `docs/old_site.md`). Their rows in `ImportedRecord` have the source `calendar` and `expenses`, and those of the lessons `lessons`.
- An activity from a sheet is always tentative. A session of the Patufets gets the `Term` of its date (`CalendarRow#term`), and one that has a term already keeps it. One that can be an activity that is here waits as a `CalendarRow`, and two that are both here are an `ActivityPair`. `Activity::Likeness` says which can be the same and which are certain, and `ImportMatch` is what the page shows.
- `Activity::Joining` makes one of two. What an activity gets with `has_many` moves by itself, and a test asks for its name. What there can be only one of goes in `ONE_OF_EACH`, or in `both_worked_on?` when neither may be lost. A `has_one` needs a rule of its own there, and the test asks for its name too: `album.take_in(other)` puts the photos of two galleries in one, where those that come wait to be published. A text that is public stays, and `ask_to_look_at_texts` leaves one `Task` when somebody has to be looked for in its photos or videos. Whoever had signed up hears only of another hour or place than they knew.
- An activity that an import creates takes nothing from the manual of its series, which would write tasks.
- `old_site:import_lessons` (`Sheets::Lessons`) brings the packs of lessons that are not used up. Such a pack is `paid` without a `Payment` (`paid_before_platform?`), and `given_before` says how many of its lessons were given by then. Whatever reads the payment of a pack expects that there can be none. A member can stop one, which gives nothing back: the note says what goes back by hand.
- An imported expense is written with its state, without `submit` or `approve`, which tell the board. `Sheets::Expenses.ask_for_readings` asks the assistant later.

**Corrections of the old texts.** Each text of the old site is read once in both languages, and what is wrong in it is a `Correction` that waits until a member approves the whole list. `docs/reading_the_old_texts.md` is for whoever reads.
- `bin/rails "corrections:texts[folder]"` writes out what nobody has read as it is now, and `bin/rails "corrections:load[file]"` loads what was found. Both files hold texts of the Casal: they never enter a repository, a log or an incident.
- A `TextReading` says which version of a text was read (`Edition#reading`). A correction belongs to one version too, and names words that are in it once. When the text is another by now, or a member has a draft of it (`being_written?`), the correction is left out of the approval and shown apart.
- `Correction::Approval` publishes only what the member had on the screen, each record in a transaction of its own. Drafts that a later import left go out with it once they have been read, also without corrections. A correction never writes a draft before that, so it is in nobody's way.
- `Correction.waiting`, `Correction::List.new.new_texts` and `TextReading.unread` are what is left to do before the site opens.

**Activities.** An `Activity` is a record with texts, a date and a kind. Its page, its place in the lists and its phases all come from it.
- `activity.kind` answers what depends on the kind (`page?`, `payment?`, `sign_up`, `newsletter`, `social_drafts`, `calendar`, `grant_line`). No other code asks which kind it is: a new question is a new column of the table in `Activity::Kind`.
- Only the phase is stored: `tentative`, `save_the_date`, `details`, `recap`. `activity.enter("details", by:)` moves it on and publishes its `first_text`, the one that is not a translation. `cancel(by:)` keeps the page, and `take_up_again` undoes it. `finished?` and `sign_up_state` come from the dates, each time they are asked.
- Nothing runs when a sign-up opens or closes. Saving the dates writes the purges of those moments, so a new moment that changes a page goes in `times_that_show`.
- `Activity.dated` leaves out the standing ones: each `GrantYear` has two, without a date, for what belongs to no other activity. In a public page use `Activity.listed.shown_in(language)`.
- The form to sign up goes into the section `inscripcio` of `public/activities/_sign_up`, which gives an email address instead while `Booking.open_for?` is false or the part `sign_ups` is off.
- The block of a list shows posts, activities, or both in one grid (`activities_and_posts`): the next activities first, each with its state in a few words, and the newest posts in the places that are left. While the part is off it shows posts alone.
- The part `activities` needs no key. What writes to Google Calendar belongs to the part `calendars`.
- `activity.duplicate(by:, starts_at:)` copies what `Activity::Duplication::COPIED` names. A part adds its association there, and its record defines `copy_to(activity, days:)`.
- `Holiday.on(date)` gives the public holiday of Japan of a day, or nil, from `config/holidays.csv`. A year that is not published yet raises `Holiday::UnknownYear`: ask `Holiday.known?(date)` before. The government publishes the next year each February, and `HolidayRenewalJob` looks for it each week and keeps it in `HolidayList`. The board has an incident only if the next year is still missing in December. The file is where a new platform starts: `bin/rails holidays:renew` writes a newer one, to commit it.

**The Patufets.** A `Term` is a season of a year, with its `sessions`: activities of the kind `session` that have its `term`. `in_terms` in `Activity::Kind` says which kinds can have one.
- `/patufets/programacio` shows the last four terms that have a session to show, so a term has no state of its own. The colours of a season are the classes `season-*` in `application.css`: white can be read only on the dark one.
- `Term::NewSession` adds a session with the place, the numbers, the questions and the ways to pay of the last one.
- `activity.for_families?` is yes for a session of a term. Somebody who is signed in then ticks children of the family (`booking.bring(children)`), and nobody is asked again what the family has saved. Everybody else gets the usual form, and an address that is typed never shows a child.
- `Attendee#child` is the saved child, or nil for a guest. The attendee keeps a copy of that day, and `allergies_now` and `photos_now` say what the family says today: whoever looks after the children gets those. Reading them also writes down who did.
- A child is once in a session: `activity.attendees_of_children(ids)` is read inside the transaction that takes the places. What gives a place in another way, as a payment that comes late does, asks for it too.
- `/compte/familia` shows every adult of a family the same children and sign-ups (`Booking.of_family`). `child.save_from_family` is for a parent and `save_settings` for a member.
- `Contact.hearing_of_patufets` are the adults of the families with children, without those who stopped these mails (`contact.stop_family_messages`). Nobody else gets them. The link to stop has a secret of its own, `identity.family_messages_secret`, because people forward these mails: it opens nothing else.
- What the families are told is a `GuestNotice` (see below): `calendar` of a `Term`, and `details`, `change` and `cancellation` of a session. `GuestNotice.waiting_for(about, kind)` gives the one that waits, or a new one. `family_mailer/_words` is the text of the mail and the one to paste in the group of the families: never put there a child, the link of a booking or anything of one person.
- `session.sheet_links` are the personal links to the list of a session for its teacher, at `/patufets/llista`. They end with the day of the session, also when it moves, and one that has ended does not come back. Each opening is a `PersonalLink::Opening`, and each saved child that was read an `AccessRecord`.
- Tests use `test/support/patufets.rb`.

**Calendars.** Two calendars of Google are written from the activities, one public and one for the board. Nobody edits them by hand.
- `GoogleCalendar` has one row for each. Its work compares the whole calendar with `CalendarEvent.wanted_in` and writes what is different, so nothing says what changed. `GoogleCalendar.ask` asks for it, and a model that includes `InGoogleCalendars` does so when it is saved. After `update_all` or `EdgePurge.once_for_everything`, call it: what an import saves does not ask.
- What an event shows is decided in `CalendarEvent`. Its identifier is that of the activity without hyphens, or `festiu` and the date for a public holiday. Any other event was added by somebody and stays. Google gets only what ends on `CalendarEvent::KEPT_FROM` or later, so an import of old activities needs no rule of its own.
- `CalendarCheckJob` compares them each night. What it had to write is a `CalendarRepair`, which the workspace shows.
- While the part `calendars` is off nothing is asked of Google, and switching it on writes everything. `bin/rails calendars:try` tries the real ones.
- `/calendari.ics` and `/ja/calendari.ics` are what people subscribe to. They need no key, hold the activities of the site without those that finished more than a year ago or were cancelled and are over, and **their addresses never change**. Times are in UTC, so that every application shows its own hour.

**Galleries.** The `Album` with an `activity` is the gallery of that activity, at the address of the activity and `/fotos`. `/fotos` lists them all.
- `album.pick(ids, offered:, photographer:)` says which photos go in, and `album.publish(photo_ids:, by:)` shows them. A photo that is picked later waits for the next `publish`. `album.withdraw` hides them all. Visitors get `album.shown_photos`.
- The web versions of a photo with `in_gallery` carry the logo and `photo.credit`, which `Photo::Mark` draws, also where the photo is used elsewhere. The original never does. `photo.mark` is what they say now: when it is not what it should be, `follow_mark` makes them again. The new ones are `waiting` rows until all are there, and meanwhile visitors get those of before, so ask `ready?`, not `done?`.
- The picture for social networks of an earlier mark is in sent mails: its address leads to the new one through `former_keys`.
- Never put the name of whoever sent or refused a photo in a public page: the credit is what a member wrote.

**Photos that people send.** While a member keeps the link of an activity open (`activity.open_photo_link(by:)`, a `PersonalLink` of the task `photo_sending`), whoever has it says a name, which makes a `PhotoSender`, and sends photos with the secret of that one. The page needs the part `photo_uploads` and the published texts of `PhotoSender::LEGAL_TEXTS`, which say what they agree to. What they accept is kept as `Consent`s of the `PhotoSender`, because nobody there has a contact. When one no longer counts, the page for the photos sends them back to accept again.
- `PhotoUpload.receive(file, from: sender)` gives a `Photo` that is held back, in the album of the activity, or one with the reason in its errors. A link takes 300 photos and 3 GB in all.
- The name is for members alone, and the photo does not take the credit of its album: a member writes who took it.
- The upload is `Claimable`: when a member has looked at the photo, a JPEG without its position goes to the folder of the activity in Drive, and it goes to the bin there when the photo is deleted. One that Drive does not find any more leaves an incident, because somebody can have moved it.

**Folders in Drive.** Each activity whose kind has `folder` gets one before it begins, such as `2027.03 Calçotada`. `Activity::Folder.carry_out_unfinished` looks every minute for what has none or has another name by now, so nothing says what changed. A name that a member gave by hand stays until the activity changes.
- What we make in Drive carries a mark of ours (`mark:`), and `find` looks for it before making it again. Never link to Drive from the site.
- Without `google_service_account` or `google_activities_folder_id` the folders and the copies wait, without an incident.

**Who does not want to appear.** `PhotoCheck` is the one place that every use of a photo or a video asks before it is public, and `Activity::RefusalSearch` says who to look for.
- `PhotoCheck.missing(photos_or_videos, activity:)` gives the checks that somebody still has to do, and none when there is nobody to look for. Show them with `render "gestio/photo_checks/form"`, and keep the answer with `PhotoCheck.pass`. A photo of the album of an activity is of that one, whatever `activity` says.
- `edition.publish(by:)` asks for the photos and videos of the text that visitors do not see yet, and fails with `:people` on `:base`. While nobody can open the page it asks for all of them, and so does showing a hidden page again. With `by: nil`, for an import, it does not ask. A record whose texts are about an activity says so with `activity_photographed`. A block that shows people in another way than with `photos` overrides `photographed`.
- An issue of the newsletter asks again before it is sent.

**A photo that somebody wants gone.** `PhotoRemoval.carry_out(photo, by:)` deletes it with every other that is the same picture, and stays `open?` until each network where it was posted has been cleaned. It never says who asked.

**Drafts for the social networks.** The platform publishes nothing on a network. When an activity enters a phase, and its kind has `social_drafts`, it gets a `SocialPost` with a `SocialDraft` for each network and language. A member copies the text, saves the picture and says that it is posted.
- Only `activity.enter` prepares them, so an import writes none. `activity.prepare_social_post` makes those that are missing.
- `draft.text` is nil until somebody writes one: `draft.words` then comes from the activity each time (`SocialDraft::Wording`), with its new dates and prices. `SocialDraft.typed(text, mark:)` gives what to save of a form. A posted text is the one that was on the screen, and stays as it was.
- What a network accepts is in `SocialDraft::Network`, and nowhere else. A text that is too long is told, not refused, because some accounts can write more.
- `SocialDraft::Picture` makes the JPEG of a network each time that it is asked for. It never cuts: it adds white around the picture.
- `post.picture_ready?` is no while a photo has people to look for. `activity.photo_refusals(photo)` says who they are: from the confirmed bookings for a photo that was uploaded after the activity began, and otherwise everybody who ever refused and every child without a yes, registered or in an earlier booking, because it can be of any other day. A booking without names, of an activity that does not ask for them, can bring anybody who ever refused. `PhotoCheck` says that a member has looked for them in one photo. A new refusal asks again. A child that was looked for in a photo is not in it, whatever its family answers later, so that one is not asked again. Ask `PhotoCheck.of(activity, photo).needed?` before a photo of an activity goes anywhere else, and show what is missing with `gestio/photo_checks/_check`.
- A photo that is deleted, with a draft that was posted with it, asks for a `Task` with `draft.ask_to_take_down`. Finishing the task and `take_down(by:)` are the same. An activity cannot be deleted while a photo that was posted with one of its drafts is still out there. `update_all` and `delete_all` ask nothing.

**Tasks.** A `Task` is something that a member has to do by a day. Any part asks for one, about any record:

```ruby
Task.ask "Retorna 3.000 ¥ a Square", kind: "square_refund", about: refund, due_on: 3.days.from_now.to_date
```

- The record includes `HasTasks` and has a view `gestio/tasks/_<record>`, which gets it as `subject` and links to it. `responsible:` and `details:` can be given too.
- While one of a `kind` is not done, asking again for the same record gives that one, so a job can run twice.
- `task_done(task)` of the record runs once, when it is finished, in the same transaction. `task_taken_back(task)` runs when they say that it was not, and `false` refuses it. A part that sees by itself that it is done calls `task.finish(by: nil)`.
- The name is shown on Discord: never who a person is. The details stay in the workspace.
- `TaskNoticesJob` tells the board of each on its day, during the day, with `task.tell`. A task that gets another day is told again.

**Manuals and plans.** A `Manual` belongs to a `Series`, which is a yearly activity, and says what to do how many days before, with a budget, what to buy, suppliers and texts of mails. An activity has the same for its own day, except the mails, which it shows from the manual.
- A new activity of the series takes the manual by itself, unless its day has passed. A copy of last year's takes the manual as it is now, and then what only last year's had. Moving the day moves the tasks that are not done, but none that a part asked for.
- `Planned` is what both have in common, and `owner.lacking(other)` and `owner.take(pieces)` move pieces between them without doubling. A new kind of piece includes `PlanPiece` and goes in `Planned`.
- A line of the budget and the expenses are joined by the name, `Expense#budget_line`, without capitals or accents. Renaming the line renames it in the expenses. `Activity::Budget` puts what was planned next to what was spent.
- A member can begin a manual from a file of Drive: a `ManualSource`, whose `stage` says which step comes next. Only the ticked tabs are read, `send_text` sends the text that the member saw with the name of the activity and nothing else, and what they accept goes in through `Manual::Contents`, which the file of the next line uses too. Then the row and its text are deleted, and so are those that nobody touched for 30 days. The page offers it when both keys, `google_service_account` and `openrouter_api_key`, are there.
- `GoogleTabsGateway` reads one tab at a time from a spreadsheet. Google gives a document only whole, and what is in its other tabs is dropped at once.
- `bin/rails "manuals:load[FILE]"` writes a manual from a YAML file, whose form is in `app/models/manual/file_loader.rb`. It adds only what is missing, so it can run again. Such a file is of the board and stays out of the repository.

**How an activity went.** A `Recap` holds how many people came, a report of 400 to 3,000 characters and what to change next time. It is for the board and for the report of the grant, and never for a public page.
- `RecapRequestsJob` asks for it each morning with a `Task` of the kind `recap`, once for each activity that was announced and has just finished. `recap` in `Activity::Kind` says of which kinds.
- What to change next time shows in the manual of the series and in the next activity. It is read from the recaps, and nothing copies it.
- `recap.begin_post(by:)` begins the draft of a post with the report.

**Expenses.** An `Expense` is one receipt: a `draft` when its photo arrives, then `sent`, then `approved` or `refused`. Only approved ones count.
- `submit(seen:, **fields)`, `approve(by:, seen:, **fields)`, `refuse(by:, seen:, reason:)`, `correct(by:, seen:, **fields)`, `replace_receipt(arrival, by:, seen:)` and `delete_unsent(seen:)` are the only ways to change one, also from another service. `seen` is the `version` that the person had read: another one by now raises `Expense::Conflict`. Each says false when it was not done, so a button that is pressed twice approves once. `Expense.rename_budget_line` is for a line of the budget that changes its name.
- A change in one of `Expense::APPROVED_FIELDS`, or another receipt, sends an approved expense back to `sent`.
- `activity_choice` takes the id of an activity, or `running` or `adult_classes`: the date of the receipt then says which grant year's, and creates the year when it is missing. The grant year and line follow from the activity until the treasurer chooses others.
- `expense.warnings`, or `Expense::Warnings.of(expenses)` for a list, looks for the causes for which the Generalitat refused expenses before. They are worked out each time and stop nobody. What its form cannot hold, such as more charged than the receipt, is refused when it is saved.
- Sums use `cost_to_activity` and `cost_to_grant`, because an empty field means the whole receipt, and a receipt that is split over two activities is two expenses. `GrantYear#expenses` goes by the year that each one is charged to, and `CasalYear#expenses` by its date, without those of outside entities.
- What a person saved stays when a receipt is read, also a currency without its amount. Another receipt changes only the receipt, the state and the buttons on the page, so what was typed stays.
- The part `expenses` needs no key. With `openrouter_api_key`, each receipt is read by itself. What was read fills only the empty fields of the form, marked, and is saved when a person sends the form. `expense.reading` is what was read, also before anybody confirmed it. For the treasurer's fields the reading stays undecided until they save.
- A picture is kept as it came, in `receipt`, and as a JPEG that every browser shows, in `picture`.
- The parameters `expense`, `receipt` and `reason` never reach the log: give a form about money the same names.
- `expense.sender` says who sent it. `submitted_by` is a member, or nil for a receipt of an outside entity.

**Accounts.** The money of an activity is added up in one place, and every page and export takes it from there.
- `Activity::Income.new(activity)`, or `.of(activities)` for many, adds what was paid for the models of `PAID_FOR`, without what went back, and each `OtherIncome`, such as the sales of a stall. A donation belongs to the standing activity `running` of the grant year in which it was paid, as a pack belongs to `adult_classes`, and the report of the grant counts it among the other income, not as paid by participants. Whatever else is paid for an activity goes in `PAID_FOR` and gets a line of its own in `gestio/activities/accounts`. It belongs to the grant year of the activity, whatever day the money came.
- `Activity::Accounts` puts it next to the approved expenses and what Stripe keeps, which is a cost. It is the money of the Casal only: what an outside entity paid is told apart.

**The comparison with Stripe.** `StripeComparison.new(from, to)` puts our online payments, refunds and fees of some days next to Stripe's list of what moved, `StripeGateway#movements`, and gives each `Difference`. It keeps and corrects nothing.
- Both sides are joined by the identifier and not by the day, because each side writes down another moment.
- Only the money of the keys in use is compared: `test_data` for the test keys. What was paid or given back by hand is not at Stripe.
- What Stripe moved for something else, such as money that a bank has claimed, is a difference too. Its transfers to the bank are not.
- A test writes Stripe's list with `Fake::StripeGateway.movements=`. Without it the fake says what our rows say.

**The changes since a moment.** `ChangesSince.new(moment).list("payments")`, `"sign_ups"` or `"departures"` is for going back to the old site. `ChangesExport#take` makes the file and writes down who took it. Payments, refunds and sign-ups are found by `updated_at`, so a change of one with `update_all` or `update_columns` is not in the list. The file is never kept, and has no allergy. Whoever left the newsletter is there with `left_address`, the address that they had then, until the contact is deleted. Another file for a spreadsheet uses `SpreadsheetFile.write`, where every text is a text cell.

**The report of the grant.** `GrantReport.new(grant_year)` is worked out each time from the approved expenses of the year, also those of outside entities, and nothing of it is stored. An expense with `left_out_because` is in no row and no total, and is shown apart.
- Each amount becomes euros by itself with `grant_year.euros`, rounded to the cent as the official sheet does it, and a total adds those. Never turn a sum of receipts into euros.
- `line.progress` compares what was spent, `cost_to_activity`, with what a member typed as `to_justify`. The limits of 60% and 80% are in `GrantReport::Progress`, and nowhere else.
- `line.rows.blocks` is text to paste, in two blocks, because the columns between them are formulas. The platform never writes the file of the Generalitat. A text that a sheet would read as a formula, a date or a number gets an apostrophe in front.
- The income of an activity is in one line only, that of its kind if it has a row there. The report never shares it out, and it turns that one amount into euros whole. Another line, and the report of another year, say where it is.
- `activity.memorandum` gives the texts and what was said in Catalan. `GrantSample` holds the photos that go with them, each with the same `PhotoCheck` as a post.

**Reimbursements.** A `Reimbursement` is what the Casal owes to one `Contact`, `pending` or `paid`. Everything that is owed to a person waits in the same pending one.
- Never keep the number of an account, nor a free text where somebody would write one: only how it was paid, on what day and by whom.
- What can be owed includes `Reimbursable`, and today that is an approved expense from somebody's own pocket, and a refund that cannot go back the way it was paid. Another kind gives `owed` and `owed_to`, has the columns `reimbursement_id` and `test_data`, is named in `Reimbursement::OWED` and has a view `gestio/reimbursements/_<record>`. `money_sent(on:)` is called when it was paid.
- Each save puts the record in the pending one or takes it out, so the total is always that of now, and one that is left empty goes away. `update_all` and `insert_all` do not.
- A paid one keeps its `amount` and its records, whatever happens to them later. Its page says when they add up to something else, and `undo_payment` makes what is owed wait again.
- `reimbursement.pay(seen: reimbursement.mark, paid_by:, paid_on:, payment_method:)` pays only what the person had read, and what came meanwhile waits in a new one. It raises `Reimbursement::Conflict` when something that was read is not owed any more or is another amount.
- A contact who is owed money cannot be deleted.

**Outside entities.** An `OutsideEntity` is another group whose receipts can count for the grant. The Casal neither pays them nor owes them.
- Somebody there sends them with a personal link of the task `outside_expenses`, at `/rebuts`, and sees only what was sent with that link. The page offers only activities that visitors can see.
- Such an expense has `outside_entity` and `personal_link`, no `submitted_by` and no `payment_method`. `Expense.of_the_casal` leaves them out: use it for every sum of the Casal's money. In `Expense::Totals`, `total` is what the Casal paid, `outside` what others paid, and `to_grant` what the grant gets of both.
- What this page can say about a receipt is in both languages, under `expenses.refusals` and `photos.refusals`. The other refusals are only for the workspace.

**Sign-ups.** A `Booking` is one person's places in an activity, with an `Attendee` for each of the people and a `Booking::Product` for each unit of what is sold with it. Its state says everything: `held`, `waiting`, `offered`, `confirmed`, `lapsed` or `cancelled`.
- Change it only with `take_places`, `wait`, `accept`, `confirm(way_to_pay:, seen:)` for what is free or paid later, `go_to_pay(seen:)` and `begin_payment(way)` for what is paid online, `take_out(*pieces, by:, reason:)` and `cancel(by:, seen:, reason:)`, where `seen` is what the person had read, the total or the state (`booking.standing` for a member, which also says whether it was paid), and `reason` asks for the money after the date. Each is false when it could not be done. `take_places` and `wait` begin a new booking, only while `Booking.open_for?` is true, and then check what was typed, with errors on those fields; every other refusal is a sentence for the visitor in `errors[:base]`. When `take_places` is refused with `full`, offer `wait`.
- Each is one write transaction, and SQLite lets in one at a time. Places are given only by what is counted inside it: `Activity::Capacity.of(activity)` counts the rows, and no column holds how many are left. A new state that takes places goes in `Booking::TAKES_PLACES`.
- `activity.follow_bookings` runs after each change, each save of the activity and each legal text that goes live. It offers what is free to the list, in order, while `Booking.open_for?` is true, and passes over whoever needs more than there is. After `update_all` on activities or bookings, call it in a transaction.
- `Booking::Hold` gives the places back when their time ends. That time is `ends_at`, never `due_at`, which moves when a try fails. While a payment is under way the places stay taken until it can no longer succeed. A place that is offered is kept for 24 hours, never after the sign-up closes, and accepting it does not make that longer.
- A public page shows only `activity.availability` (`places`, `few`, `none`), which purges the page when it changes. The form says the number only when few are left, or when a group could not fit.
- In Japanese a place is 空き or 参加枠 and people are counted with 名, never 席: a walk has no seats.
- What the form asks is in `activity.asks`, and `bands_on_offer`, `most_of(band)` and `bands_without_place` say who can come and who counts. `pay_later` lists the ways to pay without a card: what costs money cannot be confirmed without one of them, or without paying it online.
- The amount of each person and product is what it cost when the booking was held, by `take_places` or `accept`. It stays, also after it is taken out. Give back money by those amounts, never by `Rate`.
- Somebody who still has to come cannot be deleted from the contacts, and an activity with bookings cannot be deleted at all.
- `booking.obstacle` says why a place that is held or offered cannot be confirmed now, or nil.
- Nobody waits for a place because a product is sold out: the form leaves it out and says so. Only where products alone are sold do people wait for them, when none is left (`stock_on_offer`). Whoever waits for a place gets it also when the product has gone meanwhile, without it.
- What people wrote about allergies is deleted 30 days after the activity, as the privacy policy promises.
- `Booking.open_for?(activity)` says whether the form can be shown and finished: the sign-up is open, what costs money can be paid, and the texts of the box and of the mails are published, with the contact phone, the name and address of the Casal (`issuer`) for what costs money, the bank account when there are transfers, and the mail for a payment without a place when people pay online. `Booking.missing_for(activity)` names what is missing, and the settings of the activity show it. While it is false the page of the activity gives an email address. A booking that exists goes on: a text that the board has withdrawn is left out of its mails, except `issuer`, for which they wait, and nobody can choose a transfer without the account (`ways_on_offer`).
- The page of the activity shows the first step in a lazy frame. The places are taken when the second one is sent, so the last one, `/la-meva-inscripcio`, always shows a booking that is `held`. A browser holds one booking for each activity: whoever goes back finds the answers, and sending them again puts the new booking in the place of the old one, with a half hour of its own.
- `booking.secret` opens that one booking until the activity has finished, and signs nobody in. Its page shows no age and no allergy. These routes stay outside the part, and so do the mails, so that people can cancel or accept a place while it is off. Whoever began when it cost nothing agrees to the confirmation by mail (`mail_question`) in the last step.
- What the last step and the mails say of a booking comes from `booking_rows`, in one place. The law fixes what has to be there before the button and what the button says: read it with the board before you take anything out.
- A mail about a booking is a `Booking::Message`, written in the transaction of the change. It leaves only while it is still true. A new one is a kind there and an action of `BookingMailer`.
- `pay_by` is the date for whoever pays later: `pay_until`, or else the date to cancel with all the money back (`refund_ends_at`, seven days before unless the board sets it), or else the beginning of the activity, or its end when it has begun.

**Classes.** A `PackOffer` is a pack on sale, and a `LessonPack` is the one of a pupil: `offered`, `paid`, `stopped` or `cancelled`.
- A `LessonPack` copies its name, price and lessons, so a new price changes no pack that was made. To correct one that is not paid, cancel it and make another.
- Change it only with `go_to_pay(seen:, consent:, reader:)`, `begin_payment(way)`, `cancel(by:)`, `mark_lesson(given_on:, seen:, by:)` (or `link:`) and `undo_lesson(id)`. Each is false when it was not done, with the reason in `errors[:base]`. `seen` of a lesson is how many were left on the page, so a button that is pressed twice marks one.
- `pack.left` counts the rows of `lessons` each time, and takes off `given_before`. A lesson that was called off has no row.
- The day when it expires can only move later. `LongContract` is the one place of the rule of the law: above 50,000 yen and longer than two months, both at once, cannot be sold. Whatever sells classes asks it.
- `pack.stop(because:, by:, seen: pack.mark_to_stop, number:, note:)` ends a paid pack before its lessons do. `number` of the lessons that are left are paid back at `value_of(number)`, rounded up to a whole yen. Before the first lesson, and when it is the Casal that cannot give them (`"casal"`), all that is left goes back and nobody decides it, unless a member had given back a part of the payment before (`member_decides?`). Paying back less needs a note, which the pupil reads in the mail.
- What is paid belongs to the standing activity `adult_classes` of the grant year of that day.
- `LessonPack.missing` names what a pack needs before it can be paid. Until then none is offered, because the mail with the link leaves at once. It is paid only online.
- The teacher is a contact with the role `teacher`, and marks lessons at `/les-classes-que-faig` with a personal link of the task `lessons`, whose subject is that contact. The link opens nothing once the contact has no longer that role. The page shows the names of their own pupils, their packs and what is left: add nothing else about a pupil.
- `/el-meu-paquet`, the page of the teacher and the mails stay outside the part, so that whoever has a pack keeps it while the part is off.
- The block `classes` shows the packs on sale, or the form in a lazy frame. A `ClassRequest` is only that form: `send_in` writes a `ContactMessage` with a subject, so a request is a conversation of the inbox, or a mail to info@ while that part is off.

**Courses.** An activity of the kind `course` is bought once for all its dates, and `Activity::Course` holds what is special about it.
- `fewest` is the minimum of pupils, two unless the board changes it. A pupil is somebody confirmed who needs a place, so whoever is in `bands_without_place` does not count.
- A `CourseDecision` is due three days before the course begins. It writes `goes_ahead_at`, or cancels the course and gives back all that was paid, without anybody confirming it, and each confirmed booking gets the mail. The `GuestNotice` of that cancellation is only for the others: those who wait, and whoever has no address. It waits while somebody who could complete the minimum still holds a place, or was offered one, until a day before the course. Its reminder is prepared after the decision, and money that is noted once the course was called off goes back at once.
- A course that is moved or planned to begin sooner than that has no decision, and neither has one whose details are not published on that day: a member decides.
- `goes_ahead_state` is what the page, the booking and the workspace say. `LongContract` refuses its price as it does that of a pack.

**The guest list.** `GuestList.new(activity)` reads once who has a place, for the page and the file. Nothing keeps who came: the board counts it afterwards, in the `Recap`.
- `booking.put_on_list(seen:, way:, received_at:, by:)` is for somebody that a member writes down. It also works when the sign-up is closed or the activity is over, but never gives more places than there are. While the sign-up is open those who wait come first; afterwards the form says that they are there. `Booking.ways_by_hand(activity)` lists what `way` can be: `cash`, `transfer` and `square` are money that has come, the ones with `later_` are still owed, and `free` costs nothing.
- Such a person has accepted nothing, so there is no `Consent`, and an answer that allows photos is dropped. `email_address` can be empty: whatever writes to the guests has to expect that.
- `booking.make_free(seen:)` is for somebody who has not paid and does not have to.
- A `TicketCode` is a word for one activity that makes one ticket of a booking cost `price`, the one for which it saves most. Its uses are counted from the bookings inside the transaction that takes the places, like the places, and whoever waits has one kept. The reduced amount is stored in the attendee, so what goes back later needs no rule of its own.
- `GuestExport.take(list, by:, allergies:)` makes the file and writes down who took it. `SpreadsheetFile` makes every text a text cell, so nothing that somebody typed becomes a formula. Its rows are of people: what belongs to the whole booking is only in the first of them.

**Notices to the guests.** A `GuestNotice` is one mail to everybody on the list of an activity, in the language of each one, also to those who left the newsletter. Its `kind` is `reminder`, `change`, `cancellation` or `message`, and none leaves before a member approves it.
- The change itself prepares it, with a `Task`: saving another day, hour or place, or another address or meeting point of the `Venue`, and cancelling. Another change before the approval is in the same notice, because it reads the activity each time, and going back takes it away, unless somebody signed up in between: then only they are told (`signed_up_from`). While the activity is cancelled a change waits, and comes back when it is taken up again. The board hears of each one on Discord, and again the day before while it waits. `GuestRemindersJob` prepares the reminders three days before. `activity.prepare_notice(kind)` does nothing when nobody has to be told.
- `notice.send_out(by:, seen: notice.sending_mark)` sends it once. `obstacles` says why it cannot be sent. What a change makes untrue after the approval does not leave: `still_true?`.
- What it says by itself is in `GuestNoticesHelper`, and `guest_mailer/_words` shows it in the mail and to the member, so a text to paste elsewhere can come from there. What a member adds is `body_ca` and `body_ja`, and each language of the recipients needs its own.
- A `change` is only for those who signed up before it, who can ask for all their money (`booking.moved?`). A `cancellation` is also for those who wait. Whoever has no address is named on the page.
- `GuestNotice::ToFamilies` adds the families of the Patufets, with the same approval. A delivery has a `booking` or a `contact`: whoever has a booking gets the mail about it, and the other families only what is the same for all. They hear of a change or a cancellation only when they had been told of the session. `GuestRemindersJob` prepares the `details` two weeks before the session, and the calendar is made by a member.
- **There is one way to send many mails**: `Mailing::Batch` and `Mailing::Delivery`, which the newsletter uses too. `left_at` is written before the request, a batch that has it is never sent again, and what is unclear is listed. Another kind of mail to many people includes both.
- `UnpaidPlacesJob` reminds once whoever has not paid, three days before `pay_ends_at`, without a member. The day after that date the board has a `Task`, and the places under "Pagaments" with a button that releases them (`booking.overdue?`). Whoever signs up later is there at once.

**Payments.** A `Payment` is one payment of Stripe for a card, Apple Pay, Google Pay and PayPay alike, so it can succeed only once. Its `status` is `starting`, `open`, `succeeded` or `cancelled`. The Claimable `state` is only about its work, which ends it at Stripe when `due_at` comes.
- What is paid is the `payable`, whose model includes `Payable`, is named in `Payable::TYPES` and has a view `open/payments/_<record>` and its texts under `open.payments.<record>`. The page to pay, its door and the private PDF then work for it. It defines `paid(payment)`, `payment_cancelled(payment)`, `contact`, who is owed what goes back, and `name_for_board`, its messages have the kinds `refunded` and `refund_by_hand`, and it keeps what it holds until one of them comes. Both run in a transaction and must stand being called for something that ended meanwhile.
- The row is saved before Stripe is asked. When the answer is lost, the same request with the same key gives the same payment, so ask again, never anew. What the browser needs to pay leaves only for a row that is `open`, so one that is still `starting` ends without asking Stripe.
- Cash, transfers and cards charged with Square have a row too, `Payment::BY_HAND`, which `booking.money_came(way:, received_at:, seen:, by:, amount:)` writes when a member says that they came, under "Pagaments" in the workspace or in the guest list. `Booking.unpaid` are those that still owe it. `Booking.given_up_unpaid` are those who cancelled before their money was noted: when it comes, it goes back by itself to whoever cancelled in time. `payment.undo_receipt` is for a mistake, and takes away what was going to be given back of it and was not sent yet.
- Whoever pays online for a booking or a pack, or whose cash or transfer comes before the day of the activity, gets a PDF with what the law asks for, `payment.order_details`, also when the order could not be accepted. `Payment::OrderDetails` draws it once, when the mail leaves, and nothing makes it again: what is opened later is what was sent. It leaves out a letter that its font lacks, such as an emoji (`prints?`). It never names a child or an allergy. Another kind of `payable` that sells something gives its own rows to the same class. It needs the legal text `issuer`, and without it the mail waits.
- Only `StripeWebhook`, or what Stripe answers to the server when a payment is ended, makes an online payment succeed. What the browser says confirms nothing.
- `payment.return_money(reason, amount:, note:, by:)` writes a `Refund`, whose job looks for it at Stripe before it asks for it. A payment that comes too late takes a place that is free, or goes back by itself with a mail and a `BoardNotice`.
- A refund goes back the way it was paid. What was paid by hand becomes `by_hand` and waits among the reimbursements, and the person is asked by mail how they want it. What was charged with Square becomes a `Task` of the kind `square_refund`. To the reimbursements goes also what Stripe refuses for good, but only when Stripe says that it still has that money (`holds_money_of?`): otherwise it leaves an incident, and a member who has looked at Stripe decides (`pay_another_way`). One that finds no money at Stripe waits, with an incident, and is asked for again each day.
- The `payable` also has a `contact`, who is owed what goes back by hand, and defines `refunded(refund)`, for when the money is on its way, and `refund_by_hand(refund)`, and `refund_withdrawn(refund)`, for one that is deleted with its receipt, which only what can be paid by hand needs. The first is the only moment to say that it was given back. Stripe can still say weeks later that it failed.
- Until `activity.refund_ends_at`, whoever gives up a place gets back what was paid for it without asking. After it they write a `RefundRequest`, which a member answers with `grant_all`, `grant_part` or `turn_down`. For whoever had signed up before the day, the hour or the place changed (`activity.moved_at`) it can only be granted whole, or refused when a member had noted money that never came. While one waits, the receipt that it is about cannot be undone.
- Cancelling an activity gives nothing back by itself, except a course that its `CourseDecision` calls off. `Activity::RefundList` says who paid, what Stripe has to give and what is missing there, and `confirm(by:, seen: list.mark)` sends it. After that the activity cannot be taken up again.
- `payment.refund_by_member(...)` is for what a member decides alone, such as a faulty product. It leaves the booking as it is. Nothing says which place it was for, so when one is taken out later, a member decides (`perhaps_given_back?`), also before the date.
- `Payment::Fee` holds what Stripe keeps, some seconds after the payment. The amounts of the accounts are `payments.amount`, `payment_fees.amount` and `refunds.amount`.
- To Stripe go the amount and the identifier of the row. No name, address, activity or anything about a child.
- The script of Stripe is only on `Open::PaymentsController#new`, whose security policy alone lets it in. That page holds no secret and nothing about the person, in its address or in its text, because the script can read them. The script can also read the address that somebody came from, so every page sends only the name of the site: `redirect_back_or_to` leads nowhere here, and a button that is on several pages sends `back`, as those of the tasks do. `payment_door_url` is the way in from outside, and whoever has only that address never gets the link of the booking. A page with a policy of its own says `content_for :loads_by_itself`, since Turbo would keep the policy of the page before.
- A new code of Stripe gets its words in `Payment::Refusal`. Without them it gets the general ones.
- Test keys are refused where the site is open, and real ones where there is only the address for trying (`StripeGateway.wrong_keys`). What was paid with test keys has `test_data`.
- In development and in browser tests `app/assets/stand_ins/stripe.js` draws the fields: 4242 4242 4242 4242 pays, 4000 0000 0000 9995 has no money. Then `bin/rails payments:arrive` does what the webhook would do. `bin/rails payments:try` asks Stripe itself, with the test keys.
- Tests use `test/support/paying.rb`: `paying` begins a payment, and `stripe_says "payment_intent.succeeded", payment` is the webhook.

**Donations.** A `Donation` is money that somebody gives at `/donatius`, from 50 yen, by any way that is on. It has no part of its own: the form shows while one of the online payments is on and the sentences `donation` and `data_abroad` are published, and an email address instead of it otherwise.
- `/donatius` is the `Page` of the purpose `donations`, made by `FirstContent` as `/contacte` is. Its form comes in a frame after the first block of the text (`in_text`).
- It was made when one of its payments has come (`paid?`), and nothing else says so. A row that nobody paid is deleted after 30 days.
- The person gets a mail that thanks them, and no PDF: they bought nothing. It is a `Donation::Message`, as those about the refunds are.
- Nothing goes back by itself. A member gives back one that was paid twice or by mistake under "Pagaments", with a reason that the person reads.
- It is the only `payable` without a page of its own, so nobody gets its link: `open/payments/_end_of_donation` says how the payment ended.
- A list for the board that mixes payables calls `Payable.load_for(payments)`, which knows what each kind reads, and shows `payable.label` and `payable.name_for_board`.

**Languages.** Catalan is at `/...` and Japanese at `/ja/...`, and only the address decides. `LanguageOfAddress` is the one place of this rule: `Public::BaseController`, `Open::BaseController` and `ApplicationMailer` take it from there. The routes of visitors sit in `scope "(:locale)", locale: /ja/`, and links stay in the language of the page. A mail is in the language of the page that asked for it, and an issue of the newsletter in that of the contact. The workspace has no language: from a page or a mail for visitors, give its addresses `locale: nil`. `this_page_in(:ja)` gives the address of the same page.

**Outside services.** `class StripeGateway < ApplicationGateway` lists its `keys`, which are names in the encrypted credentials. `StripeGateway.current(part: :card_payments)` gives the object to call. `part: nil` is for what belongs to no part, such as the mail for signing in.
- A call for a part that is off is refused. On the server, so is one whose key is missing: a stand-in there would say that something was sent when it was not.
- Everywhere else `Fake::StripeGateway` answers, in `app/gateways/fake/`. It inherits from the real class, so its rules hold, and replaces only what talks to the service. With `Fake::Recorder` it lists its calls in `sent` and fails after `fail_with(error)`. Every test starts with empty fakes.
- `exchange(request)` sends the request and raises `Unavailable` when another try can help and `Refused` when it cannot. Call a gateway only from a job or a `Claimable` row, which handle both, or from a task that has to fail: one of the deploy, `files:restore`, `newsletter:prepare_postmark`, `old_site:import`, `old_site:import_private`, `old_site:import_expenses`, `launch:check`, `launch:open`, or those that try a service (`calendars:try`, `assistant:try`, `payments:try`). Four places call one while somebody waits, and handle both: `SpamGuarded`, which then accepts nothing, `Open::PaymentsController#create`, which then says that nothing was charged, and `Gestio::Activities::RefundsController#show` and `Gestio::StripeComparisonsController#show`, which then say that Stripe did not answer.
- `on_the_server(stripe_secret_key: "x") { ... }` tests the real class. WebMock stops every call without a prepared answer.

**Mail.** A mailer inherits from `ApplicationMailer` and names its part with `self.part = :newsletter`. Mail reaches everybody only on the server, with both `public_site` and `mail_to_everybody` on: the board looks at the public site for weeks, with invented people, before it opens. Until then it leaves only to members of the board and to `MAIL_ALLOW_LIST`: addresses, or `@example.com` for a whole domain, with commas between them. A mail whose worker is killed is lost without an incident, so mail that must arrive has a row (see below).

**Work that must happen.** A model that includes `Claimable` has `state`, `attempts`, `due_at` and `claimed_at` (copy the columns of `webhook_events`) and defines `work`, which can run twice without a second effect.
- Saving the row starts the work. `UnfinishedWorkJob` looks every minute for rows that are due, and for rows claimed more than 10 minutes ago by a worker that died.
- An error means another try after 1, 4, 9 and 16 minutes. The fifth, or a `Refused` at once, makes the row `failed` and leaves an incident.
- `due_at` in the future makes a row wait.
- To send many rows in one request, override `carry_out_later` to do nothing and `carry_out_unfinished` to send them, and use `claim(limit:)`, then `finish` or `give_back(error)` on each row.
- When one person can start hundreds of jobs at once, give the job `limits_concurrency` and its model `self.one_at_a_time = true`, as `PhotoProcessingJob` and `Photo` have. Without the second, every row that waits gets one more job each minute. More than 20 that are ready and wait for a worker count as a queue that is stuck: `QueueFiguresJob` reports them every minute.
- If work must not be repeated, say `self.repeatable = false`. After an error or the death of its worker, a row is then not taken again: it becomes `failed` with an incident, and the board decides. Keep such work well under 10 minutes: after that its worker counts as dead.
- In development nothing runs every minute. Run `bin/rails runner UnfinishedWorkJob.perform_now` to carry out what is due.

**Incidents.** A job that fails five times, or once with `Refused`, leaves an incident, like a failed row. The same failure again adds to the open one, and the incident closes when a new try works. Give every job and every `Claimable` model a name for the board in your part's own file, under `gestio.incidents.what`. Pass records to jobs, not texts: an open incident keeps the arguments. `BoardNotice` records what is worth telling the board (see Discord).

**Discord.** The bot tells the board what waits for a person, takes receipts and lets members approve expenses. Everything that it tells is a `BoardNotice`, which the part that owns the record writes: `activity.board_notices.create! kind: "sold_out"`. There is no second list.
- A kind is an entry of `BoardNotice::Kind::ALL`, with its page in the workspace, whether it still waits, whom to call and what fills in its sentence, which is under `gestio.board_notices.kinds`. A new one needs an example in `test/support/sample_board_notices.rb`, and a kind that is not there raises. A sentence never has a name, an address, a word that somebody wrote or anything about a child: Discord keeps it.
- Each is sent once, by the job of every minute, unless somebody has dealt with it by then. `due_at` in the future makes it wait: `guest_notice_tomorrow` is for the day before. What could not leave within a day, because the part was off, is not sent any more.
- Discord that fails is one incident, `BoardNotice`, which makes no notice. The first message that arrives sends the others.
- `activity.told_full_at` says that the board knows that it is full. It is told when every place is confirmed, and again after there were places.
- `DiscordInteraction` answers a command, a button or a form within three seconds, in the hook. What takes longer is a row. A button carries the version of the expense that the notice spoke of, so a second press, or an expense that has changed, decides nothing.
- `DiscordAccount.member_of(outside_id)` is the only way from an account to a member, and gives current ones alone. A member links theirs with a `DiscordLinkCode` that they read in the workspace.
- A receipt is a `DiscordReceipt`, which copies the file at once into an `Expense.begin_with`, because its link expires. `DiscordGateway#copy` asks only Discord's own store of files.
- After a change of `DiscordInteraction.commands`, somebody runs `bin/rails "discord:try[channel]"` on the server, which registers them (`docs/first_start.md`).

**Webhooks.** A controller in `app/controllers/hooks/` inherits from `Hooks::BaseController`, is named after the service and defines `authentic?`, with `password?`, `stripe_signature?` or `discord_signature?`, and `outside_id`: the number of the event, not of the message or payment it is about, because the same number again is taken for a repetition. A failed check answers 401 and stores nothing. The one of Discord answers by itself, because Discord waits for it: it keeps no event and has no `outside_id`. `WebhookEvent` is `Claimable`, and `PostmarkWebhook.process(event)` works on the source `postmark`: a new source needs a class with its name. It only writes rows, in one transaction with the end of the event. The content goes when the work is done, or 30 days after it failed.
- A part that needs what Postmark reports about its mails adds a module to `PostmarkWebhook.listeners`, with `hear(data)`. Each one gets every report, also those of other parts, so it looks for its own mail, by `MessageID` or `MessageStream`, and returns when there is none. All of them are one transaction, repeated when one raises, so they only write rows. The kinds of report are the `triggers` of `PostmarkGateway#prepare_stream`, for the streams of the newsletter; the one of the ordinary mails, `outbound`, is set in Postmark's own pages (`docs/first_start.md`). Mail that people send to us is no report: it has a controller and a source of its own.

**Who is signed in.** An `Identity` is an email address that can sign in, by a code or a passkey. `Member` is somebody of the board, and `Session` is a browser where an identity is signed in.
- In `Open` and `Gestio` controllers and their views, `Current.identity` is who is signed in, or nil, and `Current.member` is the same person as a member of the board, or nil. `Public` pages are the same for everybody and know neither.
- A part that keeps somebody's address, and wants that person to be able to come back, has `belongs_to :identity` and sets it with `Identity.for(address)`. Nobody else gets a code. The row alone proves nothing: never show or change what is stored because somebody typed an address. Only `Current.identity` is proof.
- A page of a participant: `class Open::FamiliesController < Open::BaseController` with `signed_in_only`. It sends others to the form and brings them back. Look records up through `Current.identity`, never by an identifier alone.
- Every controller of the workspace inherits from `Gestio::BaseController`. Whoever is not signed in gets the form, and a participant gets "not found".
- In an address of an `Open` page, name the identifier: `passkey_path(id: passkey)`. Without the name it is taken for the language.
- In tests, `sign_in(members(:anna))` or `sign_in(identities(:carla))`, who is not of the board. In development the seeds add anna@example.com, and the mail with the code is in `log/development.log`.

**Contacts and families.** A `Contact` is one person, with one address for the mail (`email_address`) and any number of others that can sign in (`identities`).
- `Contact.for(address, name:, language:)` gives the person with an address, or a new one. It changes nothing of one who is here already, because an address that somebody types proves nothing. Of somebody signed in, `Current.identity.contact`.
- What a part keeps of a person `belongs_to :contact`, and `Contact` gets a `has_many` with `dependent:`. Then it moves by itself when the board joins two contacts (`Contact::Merge`), and the test that lists what moves asks for its name.
- A `Family` has adults (`contacts`) and `children`. `child.photos_allowed?` is no without an answer. Names are encrypted, so they are sorted and searched in memory: `Contact.in_order`, `Contact.search`, `Child.oldest_first`.
- `contact.refuses_photos?` asks for a refusal of that person or of any of their addresses. `PhotoRefusal` holds it with a `source`, and it stays when the contact is deleted.

**The inbox.** A `Conversation` is what somebody from outside and the Casal write to each other, with its `messages`. It is `waiting` while the Casal owes an answer, and then `answered` or `no_answer`.
- `Conversation.begin_with(text, email_address:, contact:, name:, language:)` opens one, and `conversation.receive(text)` adds what the person writes next, which makes it wait again. Each time that it begins to wait it leaves a `BoardNotice` of the kind `message`, without a word of the text. After an answer that could not leave, the notice is the one of its incident.
- `answer(text, by:, seen:)` and `settle(as, by:, seen:)` close it, and `reopen` undoes that. `seen` is the `mark` that the member had read: another one by now raises `Conversation::Conflict`. `answer` is false when the text is empty or too long.
- `conversation.responsible` is who has to answer, or nil: read it instead of `member`, which can have left the board. Whoever answers one of nobody becomes its responsible.
- It is late after three working days, which `WorkingTime.after` counts without weekends and the holidays of Japan. An answer that could not leave does not begin that time again.
- The mail of an answer is a `Message::Dispatch`. When it fails for good, or comes back because the address does not exist, the conversation waits again and shows why. Closing it in another way, or with another answer, gives that mail up.
- A mail to info@ reaches the group, which sends it on to Postmark, and `InboundMail` reads what comes from there. Everything in it can be invented but the signature that Postmark checked. `mail.member` asks for that one: only then is an answer from a member's own mail an answer (`Conversation#take_in`), and only if it also went to the person. One that is not sure is a message like any other, and a member presses "Ja està respost". What a member wrote only to the others is a `note`. What a program answers for a member, or to no conversation, such as one of somebody on holidays after a newsletter, is not kept. A mail to the person takes nothing that is not in `shared_messages`.
- `conversation.email_address` is where the answers go. A message has an `email_address` of its own when somebody else wrote it.
- What a mail brings is hostile: its HTML becomes plain text, and its files are never opened here, neither to analyse them nor in the browser. `PrivateFilesController` only lets them be downloaded.
- `Conversation.of(contact)` also gives those that came before the person was a contact. Use it instead of `contact.conversations`.
- While the part is off, a mail that arrives is not kept.
- A new conversation is of `DutyTurn.member`, who is on duty during two months. The board chooses the first turns, and `DutyRota.continue` repeats their order each night. `LateConversationsJob` leaves one `BoardNotice` of the kind `late_message` each time that a conversation waits for too long. Its `subject.responsible` is whom to remind.
- With `openrouter_api_key`, each message that waits is read by the assistant: `conversation.reading` is what it said of the last message of the person, or nil. It is only a proposal: it labels the list and fills the form with a draft, and a person sends the answer or closes the conversation. `Message#given_for` sends what the person wrote, as they wrote it, and our answers, never a note nor what others wrote. A draft with an address that is not ours is not shown.
- Texts are plain, also those of the answers. Show them as text, never as HTML.
- `/contacte` is the `Page` of the purpose `contact`, and its form comes in a frame. A `ContactMessage` holds what was typed until it is in the inbox or, while the part is off, in a mail to info@, and is deleted then. The form shows only that address while the board has not published the sentence `data_abroad`.
- A conversation leaves three years after its last message, and deleting the contact deletes theirs.

**What other groups ask us to spread.** An `Announcement` is on the community page, `/comunitat`, from its approval until the end of its last day (`ends_on`). It is a record with texts and without a page of its own.
- `Announcement::Request` is the form. It begins a `Conversation` and the announcement with a draft in the language of whoever wrote. The answer is one of the conversation, and approving or deleting sends nothing.
- `announcement.approve(by:, seen: announcement.mark)` publishes both texts at once, and is false while `obstacles` names something or when it is not what the member had read. `take_off` undoes it. The texts of one that is not approved cannot be published in another way.
- Members approve the address that they see whole. `Announcement::Details::LINK` refuses one that hides where it leads: do not make it wider, and show it with `link_of_group`.
- One that nobody ever approved goes with its conversation. One that was approved stays, also after `take_off`.
- The form needs the part `inbox` and the published sentence `data_abroad`. Without them it gives an email address.
- A form of a visitor with a name, an address and the box includes `SentByVisitor` and its controller `SentByVisitors`. It shows `open/shared/_writer_fields`, and comes into its page with `open/shared/_form_in_page`.
- `Block::Card` is what the cards of an issue have in common: a record, a few sentences of its text, and `refusal`, which says why it cannot be in the mail now.

**Children and attendees.** Their model includes `Sensitive` and names what is encrypted: `sensitive :name, :birth_date, :allergies`. It then raises in a public page, and `test/integration/sensitive_data_test.rb` tries every other way out: the assistant, the log, incidents, error reports and the subjects of mails. Add the names of its parameters to `filter_parameter_logging.rb`.
- Reading one of these fields of a child, or the name or allergies of a minor in a booking, writes an `AccessRecord` in that request with who read it, before the answer leaves. No controller asks for it. One that answers without knowing who asks raises, except for whoever has the link of that booking (`own_booking?`). A copy of a saved child counts as the child, and its record shows on the page of the family; that of a guest shows on the list of the activity. Read `attendee[:name]` where nobody gets to see it, such as in a comparison. `test/integration/every_look_at_a_child_test.rb` opens every address as a member, a parent and whoever has a link: a page that shows a child in a new way needs an example in `SAMPLES`, and a new kind of link its secret in `secrets`. `pluck` reads without a record and is not seen, and neither are `child[:name]` and `child.attributes`: load the records and call `child.name`.
- A list that does not need the names does not read them, or each visit to it counts as opening every child: show `children.count`.
- The keys are in the credentials, under `active_record_encryption`. Without `config/master.key` nobody can read that data again, not even from a good copy of the database.

**How long things about people stay.** The privacy policy promises these times, so a change here is a change there. `Retention::RULES` is the whole list of what leaves by itself, each a method of its model that says how many it was. `RetentionJob` runs them each night and writes the counts in the log, never who. A rule that fails stops no other.

| What | Holds | Leaves |
|---|---|---|
| `Child`, `Family` | Name, birth date, allergies, photos | When the family deletes it, or a member. Not while the child is expected somewhere |
| `Attendee` | Name, age, allergies, or a copy of a child | Allergies 30 days after the activity, the rest after 3 years or with the child. The number of people stays |
| `Booking`, `LessonPack` with its notes, `PastSale` | Who, and how to write to them | 3 years after the activity, the pack or the sale, or with the contact. The row stays with its payment |
| `Donation` | Who, and how to write to them | With its payment, 30 days later when nobody paid it, or with the contact |
| `Payment`, `Refund`, `Expense`, `Reimbursement`, with their files | Who paid or was paid | 10 years after the end of the financial year. One that is still owed stays |
| `Conversation`, `Message`, files, `ContactMessage`, `ClassRequest` | What people wrote | 3 years after the last message, or with the contact |
| `Proposal` | What the assistant got and answered | With the message or the receipt |
| `WebhookEvent` | What a service sent | When it is worked on, or 30 days after it failed |
| `Subscription`, `Consent` | Who asked for what, and when | 3 years after the last issue that they got. Without the contact only `left_address` stays |
| `Contact`, `Identity`, passkeys, sessions | Name, addresses, phone | Once a year those of whom nothing was heard for 3 years (`ContactCleanup`), or when they ask |
| `PhotoRefusal` | Name and address | The night after it is lifted |
| `GuestExport`, `ChangesExport`, `TicketCode` notes, `PersonalLink`, `PhotoSender`, deliveries of mails | Who took, got or sent something | After 3 years. A `PhotoSender` without photos goes when its link ends, with what it accepted |
| `AccessRecord` | Who read a child | With the child or the guest |
| `DiscordReceipt`, `DiscordLinkCode`, `AccessCode`, `SubscriptionRequest`, `PasskeyChallenge` | What was needed for a moment | After minutes or days |

- What forgets one record in several writes does it in one transaction. A night that stopped between them would not find that record again.
- `Attendee.forget` is the only way to take a child away from who came: it keeps what the family said last about photos.
- A new table that holds something about a person needs a rule or an owner whose deletion takes it along, and a row above. `test/integration/nothing_left_behind_test.rb` looks for the words of a deleted message, and of a deleted family, in every column of every table, every file and every job, and finds a new table by itself.
- The financial year begins in `config.x.financial_year_begins_in`, and `CasalYear.kept_from` is the first day whose accounts must still be here. A payment is asked with `payer` who made it, because the contact can be gone, and `remember_payer` keeps it. A refund can be without its payment (`outlive_payment`).
- What a contact leaves behind is in `Contact::Leaving`. `contact.unfinished` says what holds somebody: a sign-up, lessons, money, a transfer that can still come for 90 days, or a mail. `contact.leave` deletes at once, or writes `asked_to_leave_at` and the job of each night ends it, unless the person began something new. A message is nothing new, but it has to be answered first.
- A family deletes itself at `/compte/familia/baixa`, after a code that is at most 15 minutes old when the page is opened, and the page can be sent for 15 minutes more: `Family::Deletion`. The page says first what is cancelled, what comes back, what is open and what stays. With the account it can take ten photos along, once, which go for everybody.

**The newsletter.** A `Subscription` is one subject of `Subscription::SUBJECTS` that a contact receives, from when they said so until they left. Coming back is a new row.
- Send to `contact.subjects`, or to `Subscription.current.where(subject:)` without repeating a contact: after two are joined, one can have the same subject twice. The mail goes to `contact.email_address`, and confirming an address makes it that one.
- Only the person adds a subject: in the box, which writes a `SubscriptionRequest` that counts when its link is confirmed, or in the page of the subjects. Nothing else calls `subscribe`: buying or attending adds nobody.
- Every issue of the newsletter carries `preferences_url(secret: contact.identity.newsletter_secret)`. This link has no end, and works while the part is off.
- `contact.leave_newsletter(because:)` stops all the subjects or those in `subjects:`. `Subscription::PostmarkReports` calls it for a complaint, and when the main address does not exist.

**The issues of the newsletter.** A `NewsletterIssue` is a record with texts and without a page: its title is the subject of the mail, and publishing a text is how a member approves it.
- `NewsletterMailer.issue(editions, to:, secret:)` makes the mail: one edition for whoever reads in that language, and both, the Catalan first, for a contact without a language. `gestio/butlletins/:id/mostra` shows it.
- `issue.obstacles` says why it cannot be sent now, and `issue.send_out(by:, seen: issue.sending_mark)` sends it to those of `issue.reached_now`. While mail does not leave for everybody these are the board and the allowed addresses, the issue can still be changed, and the others can get it later. Once it was sent to everybody (`sent?`) its texts stay as they are.
- Each person has a `NewsletterIssue::Delivery`, which points at the text that they get, and at most 100 of them make a `NewsletterIssue::Batch`, which is one request, in the stream of a subject that these people receive. `left_at` is written before the request: a batch that has it is never sent again, and Postmark is asked which mails it has. Those that stay unclear are shown to the board.
- Postmark has a stream for each subject, `PostmarkGateway.stream_of(subject)`, made by `bin/rails newsletter:prepare_postmark`. A `SuppressionUpdate` tells it who left and who came back, whenever a `Subscription` changes. An import of many subscriptions uses `insert_all`, or each of them would ask Postmark. Run the task again after a change of `postmark_webhook_password`.
- `RegisteredAddress` is the one place for the address of the association. Every issue has it at the foot, and saving it fills the gap `[adreça registrada]` in the drafts of the legal texts.
- A new block kind for an issue goes in `NewsletterIssue#block_kinds` and has two more views, in `app/views/newsletter_mailer/blocks/`, one of them of plain text. Each tag of a mail carries its own style (`NewsletterHelper`), and the sheet of the layout holds only the dark colours and the margin of a phone. Its pictures are the JPEG of `photo.address(:social)`, because Outlook shows no WebP.
- `Block::ActivityCard` is an activity in an issue. All but its sentences is read from the activity each time. One that is cancelled, hidden, finished, without a text in that language, or whose part is off stops the approval, and is left out of a text that was approved before.
- `NewsletterIssue.write_welcome` writes the first issue as a draft at each start of the server, from `config/first_newsletter.yml`, if it is missing. It cannot be deleted.
- `newsletter_departure_url(secret:, subject:)` leaves one subject with one press, and all of them without `subject`. One with a subject that does not exist leaves nothing. It accepts a POST without a token, for the button of the mail programs.
- `public/logo-correu.png` keeps its name for ever: mails that were sent point at it.
- A record without a page has words of its own in the editor, under `gestio.<records>.texts`, where those of `gestio.texts` speak of the site.

**Forms that anybody can send.** The controller includes `SpamGuarded`, says `guarded_against_spam only: :create` and defines `asked`, the record with what was typed, has a route and a view for `new`, where a refusal shows the form again, and the view uses `guarded_form_with`. The form must come from a page of ours and pass Turnstile, and one place can send 20 in a minute.
- A form in a stored page has no token, so its controller also skips the check of the token. It must then not depend on who is signed in.
- A test sends it with `post_guarded` of `test/support/guarded_forms.rb`. Outside the server nothing of Cloudflare is loaded.

**Legal texts and consents.** `LegalText` holds the four pages of the footer and the sentences of the forms and mails, each with editions. `LegalText.write_missing` writes those that are missing as drafts, from `config/legal_texts/`, at each start of the server. A change in these files reaches a text that is still a draft in both languages and that no member has saved (`LegalText.follow_files`), and no other. The registered address that the board saves fills its gap in every draft, and leaves its author as it was. What is in square brackets is a gap, and a text with one cannot be published. A sentence holds only text blocks, which `block_kinds` says.
- A form asks with `questions = Consent.missing(:data_abroad, contact:, language:)`, shows them with `render "open/consents/fields", questions:`, and keeps them with `Consent.give(contact, questions, answer: params[:consent], form: "sign_up")`, which is false when the box is empty or a text has changed. All the questions of a form have one box. Pass `proven: false` when the contact was found by an address that somebody typed: that consent never answers for its owner. A sentence beside a button, without a box, is `Consent.question(:newsletter)`. Ask `Consent.published?` before showing either. Pass `contact:` only for somebody signed in.
- A consent points at the editions that were read, and counts while these are the published ones. It raises `Consent::NotPublished` while the board has not published the text.
- A new sentence is a purpose in `LegalText::SENTENCES`, its texts in `sentences.yml` and its name under `gestio.legal_texts.purposes`.

**A form that is older than what is saved.** Two members can have the same form of settings open. The second to save is refused once: the page says who saved and when, shows each setting that is not what was typed, keeps what was typed, and saves with a second click.
- A model says `has_settings :name, :address` with everything that its form shows. An association counts by what its rows say. What the application changes by itself and the form does not show stays out, or it refuses for nothing.
- The controller saves with `@venue.save_settings(venue_params, read: params[:settings_read], by: Current.member)`, which is false when it was refused or is not valid. What is no attribute goes in `typed:` and is saved in the block, as the address is in `RecordsController`.
- The form has `<%= render "gestio/settings/guard", record: @venue, save: t(".save") %>` right above its button, when the record exists already. The editor of the texts has it.
- The labels are under `gestio.<records>.fields`, without `_id`, or are those of Rails, under `activerecord.attributes`. A value that has to be put in words gets a helper `<setting>_in_words`. `test/integration/stale_settings_test.rb` asks for the labels of every model with settings, but not whether a value is understood.
- The texts have their own way, in `Edition::Conflict`, the expenses in `Expense::Conflict` and the reimbursements in `Reimbursement::Conflict`.

**Personal links.** For somebody without an account who does one task: `PersonalLink.create!(task: "teacher_sheet", subject: session, person: "Dolors", expires_at: 1.day.from_now)`, made in the workspace, and `teacher_sheet_url(secret: link.secret)`. The controller says `opened_by_personal_link "teacher_sheet"`, has the link in `@personal_link`, and its forms send `secret` again. `link.cancel(by: Current.member)` stops it at once; the page of the workspace where the link is made also shows the button to cancel it. The parameter must be called `secret` and stay out of the path (`get "sheet"`, not `get "sheet/:secret"`), which keeps it out of the application's log. A proxy in front can still write whole addresses in its own log, so every link has an `expires_at`: as near as the task allows.

**Files and photos.**
- A private file is `has_one_attached :receipt`, and its address is `private_file_path(record.receipt.attachment)`. Who may open it is answered in one place, `PrivateFilesController#may_open?`: the board, and whoever sent a receipt with a personal link, with that same link, and whoever has the link of a booking, for the PDF of its payments. A part whose files somebody else may open adds its rule there.
- A public file names its store: `has_one_attached :poster, service: :public`, and `record.poster.url` is its address. That address has no host: it works on every host of the site and in both languages, and a mail made by an `ApplicationMailer` gets the host by itself. In a page, what another site reads needs one: `image_url(photo.address(:social))`. Cloudflare keeps the file for 30 days and a browser for one. Declare the attachment before `include Claimable` when the row's work reads the file.
- A picture for the site is always a `Photo` of an `Album`; a receipt is a private file of its expense. A web page shows it with `photo_tag photo, sizes: "(min-width: 64rem) 50vw, 100vw"`, which writes nothing until the photo is ready: every size is on the disk. A list of them comes from `Photo.listed.with_web_versions` in a public page. `Photo` and `Album` are `PubliclyShown`, so a change purges the pages, and `StoredFile` purges the file itself. The picture for social networks is `photo.address(:social)`.
- `StoredFile` looks after every file, private ones too, and nothing has to call it: a new file is copied to R2, and a deleted one leaves the disk, Cloudflare and R2, also when one of them was down. While R2 fails or has no key, the board has one incident for the copies and one for the removals, and visitors notice nothing.
- A controller that sends a file uses `SendsFiles`. On the server Thruster reads the file and cuts the part of a video that was asked for.
- **When the server's disk is lost**, first restore the database, which knows the files, and then run `bin/deploy_settings FILE -- bin/kamal app exec --primary --reuse "bin/rails files:restore"` (`docs/first_start.md`). It needs the four `r2_` keys, brings back what is missing or damaged, names what R2 does not have either, and can be run again.
- A form chooses photos with `photo_picker form, :photo_ids, label: "Fotos"`, or one with `multiple: false`. The form sends a list of identifiers in order that starts with an empty text, or one identifier. `Photo.chosen(ids)` takes either and gives the photos in that order. Always read them through it: `Photo.choosable` is the one place that says which photos may be used. What is edited reads them with `Photo.kept(ids)`, so that saving does not take away one that waits.
- A photo with `held_at` waits for a member to look at it: it has no sizes and nobody can choose it until `release`. A member sees its `preview`. Only a new photo can be held back: delete one that is public.
- Whatever works with a picture through `Vips` does it inside `Photo::Memory.free_after`. Ruby frees pictures so late that an album would fill the 1 GiB of the container.
- `test/support/sample_photos.rb` draws pictures for tests. Never add a photograph.

**The assistant.** The AI answers what a task asks about a record, and the answer is a `Proposal`. The part that asked reads one that a member accepted, and decides what to do with it. A record that does something with each answer by itself defines `proposal_answered(proposal)`, and one that can stop needing an answer defines `waits_for?(proposal)`: while it is false nothing is asked, and a refusal leaves no incident.
- A task is a class in `app/models/assistant/` with `kind`, `part`, `fields`, `files` and `structure`, and its instructions in English in `config/assistant/<purpose>.md`. Copy `ReceiptReading` or `Translation`. Give it a name for the board: `gestio.incidents.what.proposal_<purpose>`.
- `kind` has no default. `:private` is for what somebody sent us, such as a receipt or a message: it goes only to a company that keeps nothing, as long as the account on OpenRouter says "ZDR only" for every group of models, and has no logging of inputs and outputs, no Broadcast, no use of them by OpenRouter and no plugin that is always on. Set that before the key is stored: no check here can see it. `:public` is for what will be on the site.
- A record includes `HasProposals`, defines `given_for(purpose)`, and asks with `expense.propose(:receipt_reading)`. Show `proposal.answer` when it is `done?` and not `discarded?` (one that was asked for again before its next try ends so, without an answer), then call `accept(by:)` or `discard(by:)`: each says false when it was not done. An answer about what the record no longer says is `outdated?` and cannot be accepted. `Proposal.to_decide` lists what waits.
- A `failed?` proposal has no answer and an incident: the page goes on without it.
- **Families, children and people who sign up never go to the AI.** Their models never include `HasProposals`, and the names in `Assistant::OFF_LIMITS` raise if one does: add yours there with the model. A field takes plain values, and a record in it raises. A name copied into a text is not seen, so give a task only the fields it needs.
- Deleting the record deletes what was asked and answered. Delete it with `destroy`.
- A test prepares an answer with `Fake::OpenRouterGateway.answers["receipt_reading"] = {...}`.
- `GlossaryEntry.in_text(text, language: "ca")` gives the words of the glossary that a text has. `bin/rails assistant:load_glossary` adds those of `config/glossary.yml`.
- `bin/rails assistant:try` asks the real models with invented texts. `bin/rails "assistant:try[/qui-som]"` translates the page that visitors read at that address, with its hidden blocks as the button does, and prints it next to what the other language has there today. Both need the key and cost a few cents.

**Translations.** Every record that includes `Editioned` can be translated: the editor has the button, and nothing has to be added for a new kind of record. One whose text the assistant does not write, such as an internal activity or a legal text, gives no `source_to_translate`, and its editor has no button. `record.ask_for_translation("ja", seen: record.newest_edition("ja")&.mark, by: member)` keeps a `TranslationRequest`, which is what asks the assistant.
- The answer goes into the draft by itself, on behalf of whoever asked, and publishing the draft is what approves it. The blocks are those of the source, with other words.
- Nothing is written when the source changed meanwhile, which leaves the answer outdated, nor when somebody wrote in the draft: then the answer waits, and a member decides in the editor.
- An answer whose links or addresses are not those of the source is refused, with an incident.
- The assistant gets the texts as `record.kind_of_texts`, which is `:public` unless the record says otherwise. An announcement that is not approved is `:private`, because it is what somebody sent us.
- The button is only in the language that is translated. The text that a translation comes from cannot be asked for from that translation, or each would be behind the other.

**Secrets.** The code, the secret of every link and the cookie come from the row's id and the server's key, so the database holds none of them. Changing `secret_key_base` cancels them all.

**The first member** comes from the console of the server, `bin/kamal console`, which needs the values of the deploy (`docs/first_start.md`):

```ruby
Member.create! name: "Anna Prova", email_address: "anna@example.com"
```

The others are added in the workspace, under "Membres".

**Invented data.** A table that can hold invented people, or bookings and payments made with test keys, has `t.boolean :test_data, null: false, default: false`. Everything with that mark is deleted before the platform opens.
- What a visitor sends counts as invented while `Part.trying?`: until the public site and the mail to everybody are both on, or `APP_HOSTS` has the address of visitors too. `Contact.of_visitor(address, ...)` gives the contact of a form with the mark, and never marks one that was here before, nor that of a member. `contact.keep_for_good` takes the mark away from somebody who tried the site and turns out to be real: a member, or who is on the list that a member writes, or comes with an import, or begins a conversation with a mail. A mail that answers what they tried is part of the trial. What they tried keeps it. A form that makes a row of its own marks it too, and `test/integration/trying_the_site_test.rb` sends every form: add yours.

**Deleting what was invented.** `test_data:look` shows what would go, and `test_data:delete` deletes it, with its files, in one transaction. `docs/runbook.md` says when.
- It finds the tables by the column `test_data`. A new table without it goes in `TestData::Deletion::PIECES`, with the columns that say what it belongs to, or in `KEPT`: a test fails until it does. A column with an identifier that the database does not know as a foreign key goes in `UNDECLARED`, and a text that can hold one in `MENTIONS`.
- No callback runs, because those tell people and services. When something without the mark needs what would go, nothing is deleted and it is named. Of `LEFT_EMPTY` only the column is emptied.
- `invented_with :owner` gives a new record the mark of what it belongs to. One that is joined to something invented later stays real. Only an expense follows its activity, also when that is corrected or joined with a real one, unless it came from outside.

**The guides.** `config/guides.yml` has a page of help for each part, under "Guies" in the workspace. Write a word of the screen as its key, such as `[[menu.posts]]`, never as text: the page shows what the button says today. A new entry of the menu needs its place in a guide, and a test finds a key that no page uses any more.

**The wording.** `config/wording/english.yml` has the English of each sentence that visitors read, for the person who approves them. After you write or change one, run `bin/rails wording:english` and fill in what is empty: a test fails otherwise. `bin/rails wording:page` writes the page to read, and only that person approves, with the mark that it shows. `launch:open` waits for it.

**Rehearsals.** `move_rehearsal.yml` moves invented data to an empty server, and somebody starts it by hand. A table that changes while nobody does anything goes in `Rehearsal::BY_ITSELF`, or both sides look different.

**Before the site opens.** `bin/rails "launch:check[host]"` looks at the live address and says what the platform does wrong. `launch:open` adds what waits for a person, and only says yes when nothing does. Both only look, and `LIST=file` adds old addresses that are not in the repository.
- Each answer is one line for somebody who writes no programs: what is wrong, and what to do.
- What has to be true before the opening goes in `Launch::Check` when the platform does it by itself, and in `Launch::Waiting` when a person does. What no program can see is a question in `Launch::Confirmations`: a person says yes with `launch:confirm[name]`, which is kept as a `LaunchStep`, and `launch:take_back[name]` undoes it.
- `test/support/live_site.rb` is the application behind an invented address. A test puts another answer in the place of a page.
- `test/system/journeys/` walks each of the seven ways through the platform in a browser, from beginning to end. A change of such a way changes its journey.

## How a part is laid out

Several people build parts at the same time, so a part has files of its own instead of lines in shared ones:

| What | Where |
|---|---|
| Routes | `config/routes/<part>.rb`, loaded by itself |
| Translations | `config/locales/<part>.ca.yml` and `<part>.ja.yml` |
| Texts of the workspace | The same files, under `gestio.`, in Catalan only |
| Entries in the workspace's menu | `config/workspace_menu/<part>.yml` |
| Fixtures | `test/fixtures/<table>.yml`, or `test/fixtures/<table>/<part>.yml` when several parts add rows to one table |

The file of the menu names a group, and under it each entry with the route it leads to:

```yaml
website:
  posts: gestio_posts_path
```

The groups, in order, are `WorkspaceMenu::GROUPS`: `messages`, `activities`, `money`, `people`, `website` and `settings`. One file can add to several. The text of the entry is `gestio.menu.posts` in the translations of the part. The start page of the workspace shows the same groups, and a group with one entry shows as that entry. A page is marked as open under the entry whose address its own begins with. A test fails when a list of the workspace is in no menu.

After a rebase, regenerate `db/schema.rb` with `bin/rails db:migrate` instead of merging it by hand.
