# The launch

**Before the site opens.** `bin/rails "launch:check[host]"` looks at the live address and says what the platform does wrong. `launch:open` adds what waits for a person, and only says yes when nothing does. Both only look, and `LIST=file` adds old addresses that are not in the repository.
- Each answer is one line for somebody who writes no programs: what is wrong, and what to do.
- What has to be true before the opening goes in `Launch::Check` when the platform does it by itself, and in `Launch::Waiting` when a person does. What no program can see is a question in `Launch::Confirmations`: a person says yes with `launch:confirm[name]`, which is kept as a `LaunchStep`, and `launch:take_back[name]` undoes it.
- `test/support/live_site.rb` is the application behind an invented address. A test puts another answer in the place of a page.
- `test/system/journeys/` walks each of the seven ways through the platform in a browser, from beginning to end. A change of such a way changes its journey.

**Rehearsals.** `move_rehearsal.yml` moves invented data to an empty server, and somebody starts it by hand. A table that changes while nobody does anything goes in `Rehearsal::BY_ITSELF`, or both sides look different.

**Deleting what was invented.** `test_data:look` shows what would go, and `test_data:delete` deletes it, with its files, in one transaction. `docs/runbook.md` says when.
- It finds the tables by the column `test_data`. A new table without it goes in `TestData::Deletion::PIECES`, with the columns that say what it belongs to, or in `KEPT`: a test fails until it does. A column with an identifier that the database does not know as a foreign key goes in `UNDECLARED`, and a text that can hold one in `MENTIONS`.
- No callback runs, because those tell people and services. When something without the mark needs what would go, nothing is deleted and it is named. Of `LEFT_EMPTY` only the column is emptied.
- `invented_with :owner` gives a new record the mark of what it belongs to. One that is joined to something invented later stays real. Only an expense follows its activity, also when that is corrected or joined with a real one, unless it came from outside.
