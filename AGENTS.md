# Working on the Casal platform

## What never goes in

This repository is public, with its whole history. Whatever you push, in a file, a commit message, the name of a branch or a pull request, everybody can read at once. Never put in:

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

`main` changes only through a pull request with green checks. The checks run on a draft too. Mark the pull request ready when it is finished, then ask for a review by CodeRabbit with the comment `@coderabbitai review`: once for each round, after all its corrections are pushed. A merge is not tested again when `main` has not changed since its pull request passed, within a day.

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
- **Only evergreen browsers have to work**: the current Chrome, Edge, Firefox and Safari. Write nothing for older ones.
- **The server refuses to start without a database.** An empty one would replace the good copies. Only the workflow `first_boot.yml` creates it.
- **`config/deploy.yml` names no host, port or path of the server.** They come from the environment of the deploy.

## What the parts share

The notes on each part are in `docs/parts/`. Before you change or review code of a part, or call it from another one, read its file. A new part writes its notes there, and here only what binds every part.

| File | Read it before you touch |
|---|---|
| `docs/parts/texts.md` | Editions, blocks, addresses, translations, corrections, the guides, the wording, the sitemap |
| `docs/parts/imports.md` | Anything that comes from the old site or from the sheets of the board |
| `docs/parts/activities.md` | Activities, terms, calendars, folders in Drive, tasks, manuals, recaps |
| `docs/parts/photos.md` | Files, photos, albums, galleries, who does not want to appear, social drafts |
| `docs/parts/money.md` | Payments, refunds, donations, expenses, reimbursements, accounts, the grant |
| `docs/parts/sign_ups.md` | Bookings, places, packs of lessons, courses, the guest list, notices to guests |
| `docs/parts/people.md` | Contacts, families, consents, personal links |
| `docs/parts/messages.md` | The inbox, announcements, the newsletter, Discord, webhooks |
| `docs/parts/assistant.md` | Anything that asks the AI |
| `docs/parts/launch.md` | The launch checks, rehearsals, deleting invented data |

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

**The look.** Pages for visitors use the layout `application`; the workspace uses `gestio`. The colours, `heading`, `button`, `button-quiet` and `field` are in `app/assets/tailwind/application.css`. Text on yellow is black. The menu, the footer and the social links are `MenuEntry` records that the board changes: one whose page cannot be seen yet shows without a link. A new site begins with `config/first_content.yml`, written once by `db:prepare`. The pages in `public/` repeat that first menu by hand, and a test compares them. Write dates with `l`, such as `l(date, format: :short)`, never with `strftime`.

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

**Who is signed in.** An `Identity` is an email address that can sign in, by a code or a passkey. `Member` is somebody of the board, and `Session` is a browser where an identity is signed in.
- In `Open` and `Gestio` controllers and their views, `Current.identity` is who is signed in, or nil, and `Current.member` is the same person as a member of the board, or nil. `Public` pages are the same for everybody and know neither.
- A part that keeps somebody's address, and wants that person to be able to come back, has `belongs_to :identity` and sets it with `Identity.for(address)`. Nobody else gets a code. The row alone proves nothing: never show or change what is stored because somebody typed an address. Only `Current.identity` is proof.
- A page of a participant: `class Open::FamiliesController < Open::BaseController` with `signed_in_only`. It sends others to the form and brings them back. Look records up through `Current.identity`, never by an identifier alone.
- Every controller of the workspace inherits from `Gestio::BaseController`. Whoever is not signed in gets the form, and a participant gets "not found".
- In an address of an `Open` page, name the identifier: `passkey_path(id: passkey)`. Without the name it is taken for the language.
- In tests, `sign_in(members(:anna))` or `sign_in(identities(:carla))`, who is not of the board. In development the seeds add anna@example.com, and the mail with the code is in `log/development.log`.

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

**Forms that anybody can send.** The controller includes `SpamGuarded`, says `guarded_against_spam only: :create` and defines `asked`, the record with what was typed, has a route and a view for `new`, where a refusal shows the form again, and the view uses `guarded_form_with`. The form must come from a page of ours and pass Turnstile, and one place can send 20 in a minute.
- A form in a stored page has no token, so its controller also skips the check of the token. It must then not depend on who is signed in.
- A test sends it with `post_guarded` of `test/support/guarded_forms.rb`. Outside the server nothing of Cloudflare is loaded.

**A form that is older than what is saved.** Two members can have the same form of settings open. The second to save is refused once: the page says who saved and when, shows each setting that is not what was typed, keeps what was typed, and saves with a second click.
- A model says `has_settings :name, :address` with everything that its form shows. An association counts by what its rows say. What the application changes by itself and the form does not show stays out, or it refuses for nothing.
- The controller saves with `@venue.save_settings(venue_params, read: params[:settings_read], by: Current.member)`, which is false when it was refused or is not valid. What is no attribute goes in `typed:` and is saved in the block, as the address is in `RecordsController`.
- The form has `<%= render "gestio/settings/guard", record: @venue, save: t(".save") %>` right above its button, when the record exists already. The editor of the texts has it.
- The labels are under `gestio.<records>.fields`, without `_id`, or are those of Rails, under `activerecord.attributes`. A value that has to be put in words gets a helper `<setting>_in_words`. `test/integration/stale_settings_test.rb` asks for the labels of every model with settings, but not whether a value is understood.
- The texts have their own way, in `Edition::Conflict`, the expenses in `Expense::Conflict` and the reimbursements in `Reimbursement::Conflict`.

**Secrets.** The code, the secret of every link and the cookie come from the row's id and the server's key, so the database holds none of them. Changing `secret_key_base` cancels them all.

**Invented data.** A table that can hold invented people, or bookings and payments made with test keys, has `t.boolean :test_data, null: false, default: false`. Everything with that mark is deleted before the platform opens.
- What a visitor sends counts as invented while `Part.trying?`: until the public site and the mail to everybody are both on, or `APP_HOSTS` has the address of visitors too. `Contact.of_visitor(address, ...)` gives the contact of a form with the mark, and never marks one that was here before, nor that of a member. `contact.keep_for_good` takes the mark away from somebody who tried the site and turns out to be real: a member, or who is on the list that a member writes, or comes with an import, or begins a conversation with a mail. A mail that answers what they tried is part of the trial. What they tried keeps it. A form that makes a row of its own marks it too, and `test/integration/trying_the_site_test.rb` sends every form: add yours.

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
