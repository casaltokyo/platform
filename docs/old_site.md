# Bringing the old site

How the texts, photos and files of the old site come to the platform, the first time and again. It only reads there, and changes nothing.

## Before

1. The keys: `bin/service_key wix_api_key wix_site_id`, and the pull request that `docs/first_start.md` describes. The key only has to read.
2. Those of R2 too, because everything that comes is copied there.
3. A folder on your machine, outside the repository. `lib/wix/folder.rb` says what can be in it. It has names of people, so it never goes into the repository.
4. No merge into `main` while it runs: a deploy stops it.

## Bring it

`FOLDER` is that folder, and `FILE` the one with the values of the deploy:

```sh
tar --create --directory FOLDER . | bin/deploy_settings FILE -- bin/kamal app exec --primary --reuse --interactive "bin/rails old_site:import[-]"
```

The folder travels inside the SSH connection. The server puts it in a temporary folder and deletes that when the import ends, also when it stops with a message. What is printed are counts, and, when something stops the import, what stopped it: the title of a text, or the name or identifier of a file or gallery. If the container itself is stopped in the middle, the temporary folder stays in it until Kamal removes the container.

First come the originals of all photos and files, which takes long the first time. Then the photos of the texts and pages, and at the end all the texts at once.

| What it says | What to do |
|---|---|
| `These originals did not arrive: …` | Run it again. It asks only for what is missing. When the same one has another size than the list says each time, `Wix::Archive` has to stop comparing it |
| `The old site has 150 posts and gave 149` | Somebody was writing there. Run it again |
| `… cannot be used` | Put a smaller or converted one in `FOLDER/files`, with the name that the message gives, and run it again. A video has to be an MP4 of at most 95 MB |
| `Not there any more: …` | The list of the old site has a file that it does not give. It goes on without it |
| `… was not brought from the old site` | A text shows such a file, or one that is not in the list. Put another one in `FOLDER/files`, with that identifier for a name and its own ending, or take it out of the text there |
| `Another import is going on.` | A connection that is lost does not stop an import. Wait for it |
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
tar --create --directory FOLDER . | bin/deploy_settings FILE -- bin/kamal app exec --primary --reuse --interactive "bin/rails old_site:import_private[-]"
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

A second address in the census gives nobody access to the children by itself. The output says `Census lines with another adult: 4, 9`: look at those lines, and add that adult in the page of the family. In the same way `Contacts with more addresses` counts the contacts of Wix of whom only the main address was taken, or none when Wix names no main one. `Tickets without age` are those whose name does not say it: they came as adults without a yes to the photos.

Bring the census the first time already: who receives the newsletter and has a family also gets the subject of the Patufets then, and not in a later import.

### What it does

- **The newsletter:** whoever receives it in Wix receives every subject here, but the one of the Patufets only with a family. Whoever left it, complained, or has an address that does not work receives nothing, whichever side it happened on, also not what the families of the Patufets are told about each session. A later import never brings a subject back.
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

## Where the files are

Every original stays in the private store, also those that no page shows. A photo of the site uses that same file, unless one of `FOLDER/files` took its place, so it is on the disk once, and deleting the photo leaves the original there. A video or a document that a text shows is a second copy, which visitors can open. `ArchivedFile` has its old identifier, name and folder:

```ruby
ArchivedFile.where("folder LIKE ?", "Castanyada%").pluck(:name)
```
