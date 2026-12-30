# Activities

**Activities.** An `Activity` is a record with texts, a date and a kind. Its page, its place in the lists and its phases all come from it.
- `activity.kind` answers what depends on the kind (`page?`, `payment?`, `sign_up`, `newsletter`, `social_drafts`, `calendar`, `grant_line`). No other code asks which kind it is: a new question is a new column of the table in `Activity::Kind`.
- Only the phase is stored: `tentative`, `save_the_date`, `details`, `recap`. `activity.enter("details", by:)` moves it on and publishes its `first_text`, the one that is not a translation. `cancel(by:)` keeps the page, and `take_up_again` undoes it. `finished?` and `sign_up_state` come from the dates, each time they are asked.
- Nothing runs when a sign-up opens or closes, or when an activity begins or ends. Saving the dates writes the purges of those moments, so a new moment that changes a page goes in `times_that_show`.
- `Activity.dated` leaves out the standing ones: each `GrantYear` has two, without a date, for what belongs to no other activity. In a public page use `Activity.listed.shown_in(language)`.
- The form to sign up goes into the section `inscripcio` of `public/activities/_sign_up`, which gives an email address instead while `Booking.open_for?` is false or the part `sign_ups` is off.
- The list at `/activitats` begins with the first activity that has not started and is not cancelled, as the leaf of a calendar (`public/activities/_next`). A course that goes on is among the small cards. The day is red on a Sunday and blue on a Saturday, as on a Japanese calendar.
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
- What the families are told is a `GuestNotice` (see `docs/parts/sign_ups.md`): `calendar` of a `Term`, and `details`, `change` and `cancellation` of a session. `GuestNotice.waiting_for(about, kind)` gives the one that waits, or a new one. `family_mailer/_words` is the text of the mail and the one to paste in the group of the families: never put there a child, the link of a booking or anything of one person.
- `session.sheet_links` are the personal links to the list of a session for its teacher, at `/patufets/llista`. They end with the day of the session, also when it moves, and one that has ended does not come back. Each opening is a `PersonalLink::Opening`, and each saved child that was read an `AccessRecord`.
- Tests use `test/support/patufets.rb`.

**Calendars.** Two calendars of Google are written from the activities, one public and one for the board. Nobody edits them by hand.
- `GoogleCalendar` has one row for each. Its work compares the whole calendar with `CalendarEvent.wanted_in` and writes what is different, so nothing says what changed. `GoogleCalendar.ask` asks for it, and a model that includes `InGoogleCalendars` does so when it is saved. After `update_all` or `EdgePurge.once_for_everything`, call it: what an import saves does not ask.
- What an event shows is decided in `CalendarEvent`. Its identifier is that of the activity without hyphens, or `festiu` and the date for a public holiday. Any other event was added by somebody and stays. Google gets only what ends on `CalendarEvent::KEPT_FROM` or later, so an import of old activities needs no rule of its own.
- `CalendarCheckJob` compares them each night. What it had to write is a `CalendarRepair`, which the workspace shows.
- While the part `calendars` is off nothing is asked of Google, and switching it on writes everything. `bin/rails calendars:try` tries the real ones.
- `/calendari.ics` and `/ja/calendari.ics` are what people subscribe to. They need no key, hold the activities of the site without those that finished more than a year ago or were cancelled and are over, and **their addresses never change**. Times are in UTC, so that every application shows its own hour.

**Folders in Drive.** Each activity whose kind has `folder` gets one before it begins, such as `2027.03 Calçotada`. `Activity::Folder.carry_out_unfinished` looks every minute for what has none or has another name by now, so nothing says what changed. A name that a member gave by hand stays until the activity changes.
- What we make in Drive carries a mark of ours (`mark:`), and `find` looks for it before making it again. Never link to Drive from the site.
- Without `google_service_account` or `google_activities_folder_id` the folders and the copies wait, without an incident.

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
