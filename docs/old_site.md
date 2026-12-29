# Bringing the old site

How the texts, photos and files of the old site come to the platform, the first time and again. It only reads there, and changes nothing.

## Before

1. The keys: `bin/service_key wix_api_key wix_site_id`, and the pull request that `docs/first_start.md` describes. The key only has to read.
2. Those of R2 too, because everything that comes is copied there.
3. A folder on your machine, outside the repository. `lib/wix/folder.rb` says what can be in it. It has names of people, so it never goes into the repository.
4. No merge into `main` while it runs: the new version could change the database under it.

## Bring it

`FOLDER` is that folder, and `FILE` the one with the values of the deploy:

```sh
tar --create --directory FOLDER . | bin/deploy_settings FILE -- bin/kamal app exec --primary --interactive "bin/rails old_site:import[-]"
```

It runs in a container of its own, because one container has 1 GiB of memory and the site needs its own. The folder travels inside the SSH connection. The server puts it in a temporary folder and deletes that when the import ends, also when it stops with a message. What is printed are counts, and, when something stops the import, what stopped it: the title of a text, or the name or identifier of a file or gallery.

First come the originals of all photos and files, which takes long the first time. Then the photos of the texts and pages, and at the end all the texts at once.

| What it says | What to do |
|---|---|
| `These originals did not arrive: …` | Run it again. It asks only for what is missing. When the same one has another size than the list says each time, `Wix::Archive` has to stop comparing it, as it does with the photos of phones (HEIC) |
| `The old site has 150 posts and gave 149` | Somebody was writing there. Run it again. The list of the files is read in several orders already, because one alone skips some |
| `… cannot be used` | Put a smaller or converted one in `FOLDER/files`, with the name that the message gives, and run it again. A video has to be an MP4 with H.264 of at most 95 MB, and a photo no AVIF |
| `Not there any more: …` | The old site does not give this file. When it is in its list and a text shows it, the import stops with the name of the text: run it again later, or put the file in `FOLDER/files` |
| `Files that nobody has: 46` | Texts show them and the old site has lost them. The texts come without them, and "La web antiga" says which texts and what was written under each. To keep one, put it in `FOLDER/files` before the import, with that identifier for a name and its own ending. A number that is far from the one of the last time means that the old site refuses what it has: do not open the new site with it |
| `Another import is going on.` | A connection that is lost does not always stop an import. Wait for it |
| It says nothing more, and the connection is gone | Run it again |

Until the end no text changes, so visitors never see half of it.

## After

- **Workspace, "Fotos per mirar":** the photos of the galleries are not public until a member has looked at them, somebody who knows who does not want to appear. The pages leave them out until then.
- **Workspace, "La web antiga":** what a person has to look at in the texts.
- `bin/rails old_site:addresses` names the old addresses of `config/legacy_addresses.tsv` whose page does not exist yet. It does not name those of the folder.

Run it again as often as needed. A later import leaves drafts, holds back every new photo, and does not bring back what was deleted here.

## People, sales and messages

After the texts, a second command brings what is not public: the contacts with what each of them allowed, the families of the Patufets, everything that was sold, and the messages of the contact form. It brings all of it or nothing, and nobody gets a mail, a notice or a task because of it.

```sh
tar --create --directory FOLDER . | bin/deploy_settings FILE -- bin/kamal app exec --primary --interactive "bin/rails old_site:import_private[-]"
```

The key has to read, besides what the texts need: contacts, email subscriptions, orders of events, orders of plans, orders of the shop, payments and form submissions. In Wix each is a permission of the key with "Read" in its name.

It prints counts, and never a name or an address. What is wrong is named by its number in the list.

### What the key cannot read

Somebody prepares these files and puts them in `FOLDER`. All of them but the first can be missing. To make one, open the sheet in Google Sheets, write the names of the columns below in its first line, and save it with "Fitxer", "Baixa", "Valors separats per tabulacions (.tsv)". The other columns can stay. A date is written with the day first, 31/12/2025, or as 2025-12-31.

| File | Columns | What it is |
|---|---|---|
| `census.tsv` | `when`, `email`, `parent`, `photos`, `child_1`, `birth_date_1`, and if there are any `email_2`, `phone`, `language`, `allergies_1`, and the same for `_2` and `_3` | The answers to the census. `when` is the moment of the answer, and tells one from another, so it must not change. `photos` is yes or no, or empty |
| `refunds.tsv` | `payment`, `day`, `amount` | What was given back in the pages of Square, which Wix does not know. `payment` is the number of the transaction in Wix. Leave out what a member gave back in the workspace, which is here already |
| `totals.tsv` | `day`, `amount` | What the payments of a year have to add up to until that day. The import stops when they do not |
| `orders_without_payment.txt` | One number of an order in each line | Paid orders that rightly have no payment in Wix. The import stops at any other |
| `form_fields.tsv` | `field`, `meaning` | Only if the import asks for it. The meaning is `name`, `family_name`, `email`, `message` or `none` |

A second address in the census gives nobody access to the children by itself. The output says `Census lines with another adult: 4, 9`: look at those lines, and add that adult in the page of the family. Then run this command again before anything is sent to the families: only then is the old site asked whether that adult left its newsletter. In the same way `Contacts with more addresses` counts the contacts of Wix of whom only the main address was taken, or none when Wix names no main one. `Tickets without age` are those whose name does not say it: they came as adults without a yes to the photos.

Bring the census the first time already: who receives the newsletter and has a family also gets the subject of the Patufets then, and not in a later import.

### What it does

- **The newsletter:** whoever is a contact in Wix and receives it there receives every subject here, but the one of the Patufets only with a family. Whoever left it, complained, or has an address that does not work receives nothing, whichever side it happened on, also not what the families of the Patufets are told about each session. Leaving counts for every address that the old site has for that person, also for another contact here that has one of them, unless the old site says that the address of that other contact still reads. A later import never brings a subject back.
- **Photos:** the label of those who do not want to be in photos becomes a refusal. A child whose family did not say yes is in none.
- **Sales:** each payment counts once. The order says what it was for. Those of an activity that is here become its bookings, and the others are listed with the contact. What was paid by hand there is cash here, so what goes back of it waits among the reimbursements and not at Square. A ticket that is cancelled in Wix after the first import gives up its place in the next one.
- **Messages:** those that nobody opened in Wix wait in the inbox without a responsible. The others are closed. Those older than three years stay there, because the platform deletes them at that age.
- **What was deleted here does not come back.** Money stays in the totals without a name.

| What it says | What to do |
|---|---|
| `The old site has 500 contacts and gave 499` | Something changed there while it read. Run it again |
| `2 paid orders have no payment` | Look at them in Wix. Write those that are right in `orders_without_payment.txt` |
| `Up to 2025-12-26 the payments add up to …` | Compare with the page of payments in Wix. A sale that is missing or counted twice explains it |
| `Contact number 12: …` | It is the twelfth of the list. Correct it in Wix |
| `census.tsv has something in line 12, column photos, that cannot be read` | Correct it in the sheet and save it again |
| `There is a message without an address …` | Delete that submission in Wix |

At the end `Yen of 2025: …` says what each year adds up to, with what Wix gave back taken off. Delete the prepared files once everything is right: they have names of children.

## The sheets of the board

After the texts, two more commands bring what is only in the board's sheets. They read files that somebody prepares as the ones above, in the same folder, and each brings everything or nothing.

### Activities

```sh
tar --create --directory FOLDER . | bin/deploy_settings FILE -- bin/kamal app exec --primary --interactive "bin/rails old_site:import_activities[-]"
```

| File | Columns | What it is |
|---|---|---|
| `calendar/2026.tsv`, one for each year | `name`, `dates`, `kind`, and if there are any `time`, `series`, `cancelled` | A line of the calendar sheet. `dates` holds the day and month of each, with commas: `24/5, 15/11`. A `?` after a date says that it is not sure. `cancelled` holds in the same way those that were called off |
| `patufets.tsv` | `date`, `time`, and if there are any `cancelled`, `name` | A session in each line. It goes into the term of its date, such as "Hivern 2027" from January to March, which is made if it is missing. A member can put it in another |

`kind` is `paid`, `free`, `session` (one of many, such as a book club), `course` or `internal` (a meeting, or a date to avoid). `time` is as `10:30-12:30`. `series` is the name that an activity of every year has each time.

- It brings those from 1 October 2025 to 31 December 2027. **Nothing becomes public**: each activity is tentative until a member announces it.
- A date with a `?`, or without its hours, is listed under "La web antiga" while it is still to come. A `?` without a day is only counted.
- Put the sheets of every year and `patufets.tsv` in the folder each time. A line whose day or name was corrected is another line: the activity of the old one is then listed under "La web antiga", and the new one can wait as a repeated one of it.
- What can be an activity that is here already waits under "Activitats repetides". There a member presses once for all those that are certain, and once for each of the others. The one of the old site then brings its text, addresses and guests to the one of the board, and one of the two is left.
- The importer of the texts looks for such pairs too. Decide them before the last import.

### Expenses

```sh
tar --create --directory FOLDER . | bin/deploy_settings FILE -- bin/kamal app exec --primary --interactive "bin/rails old_site:import_expenses[-]"
```

Run it once the activities are decided, because each expense looks for its own.

| File | Columns | What it is |
|---|---|---|
| `expenses/L1.tsv` to `L4.tsv` | `issued_on`, `supplier`, `description`, `activity`, `total`, `charged_to_grant`, and if there are any `number`, `paid_on`, `tax_id`, `note`, `budget_line`, `tax`, `charged_to_activity`, `charged_to_other_grant`, `other_grant`, `official_type`, `receipt` | The lists of 2025-26 as they were sent, in yen. Leave the lines in their order |
| `expenses/form.tsv` | `when`, `name`, `activity`, `supplier`, `description`, `issued_on`, `total`, `payment_method`, `reimbursed`, `receipt`, and if there are any `note`, `category` | The answers to the form. `reimbursed` is new: yes or no, for what somebody paid from their own pocket |
| `expenses/totals.tsv` | `list`, `lines`, `charged_to_grant` | How many lines each of these files has, and what each list adds up to. The import stops when a file that is named here with lines is missing. `list` is `L1` or `form` |
| `expenses/members.tsv` | `name`, `email` | Which member a name of the form is, when it is not clear. The name `*` is who sent the lists |
| `receipts/*` | | Receipts that are not in Drive |

- **Of 2025-26 only what is in the lists comes.** The form says who paid, and which file is the receipt: the one with that date and amount. `Lines of form in no list` names the other answers of that year.
- From 1 October 2026 each answer is an expense that waits for the treasurer.
- **`reimbursed` decides whether the Casal still owes the money.** With "no" it enters among the reimbursements. The import stops when it is empty and somebody else paid, or the Casal would pay twice. It stops too when several lines of the lists are one receipt that is still owed and `charged_to_activity` does not say how much of it each one is.
- `activity` is a name, as in the form, and the nearest activity with it is taken. Where there is none, write the day of the activity instead: 15/3/2026.
- `receipt` has the links of Drive, which the platform reads when that folder is shared with its service account. It can also be the name of a file in `receipts/`, or `-` when there is none. Of several files the first two are kept, and with more it stops.

Then ask the assistant to read the receipts that wait, which fills in what is missing for the treasurer to confirm:

```sh
bin/deploy_settings FILE -- bin/kamal app exec --primary --reuse "bin/rails old_site:read_receipts"
```

### Lessons that are still owed

```sh
tar --create --directory FOLDER . | bin/deploy_settings FILE -- bin/kamal app exec --primary --interactive "bin/rails old_site:import_lessons[-]"
```

Wix does not know how many lessons of a pack were given, so each teacher writes it down. Before that, a member makes sure that:

- each pupil and each teacher is among the contacts, and the teacher is marked "Professorat";
- each kind of pack that somebody still has is under "Preus de les classes". One that is not sold any more can be there without being on sale.

| File | Columns | What it is |
|---|---|---|
| `lessons.tsv` | `email`, `pack`, `left`, `bought_on`, `expires_on`, `teacher`, and if there are any `lessons`, `price` | A pack in each line. `email` is the pupil's and `teacher` the address of the teacher. `pack` is its name in Catalan under "Preus de les classes". `lessons` and `price` are only for a pack that was not as it is sold now |
| `lessons_totals.tsv` | `teacher`, `packs`, `left` | What each teacher says that they have in all: how many packs, and how many lessons are left. The import stops when `lessons.tsv` adds up to something else |

- Each one becomes a paid pack with the lessons that are left. **Nobody gets a mail**, and there is nothing to pay. The page of the pack has the link of the pupil, to send it by hand.
- The money stays with what the person bought in the old site. A member can end such a pack early, but nothing goes back from the workspace: give it back in Square, and say so in the note that the pupil gets.
- Until a lesson is marked here, or a member changes the pack, a later import corrects it. `Packs changed here` counts those that it left alone.
- `email` and `bought_on` say which pack a line is. To correct one of these two, leave the old line with 0 in `left`, and add the right one. The import stops at a new line of somebody whose old line is missing.
- A line that is taken out of the list changes nothing. Write 0 in `left` instead.

## Where the files are

Every original stays in the private store, also those that no page shows. A photo of the site uses that same file, unless one of `FOLDER/files` took its place, so it is on the disk once, and deleting the photo leaves the original there. A video or a document that a text shows is a second copy, which visitors can open. `ArchivedFile` has its old identifier, name and folder:

```ruby
ArchivedFile.where("folder LIKE ?", "Castanyada%").pluck(:name)
```
