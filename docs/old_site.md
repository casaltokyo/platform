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

## Where the files are

Every original stays in the private store, also those that no page shows. A photo of the site uses that same file, unless one of `FOLDER/files` took its place, so it is on the disk once, and deleting the photo leaves the original there. A video or a document that a text shows is a second copy, which visitors can open. `ArchivedFile` has its old identifier, name and folder:

```ruby
ArchivedFile.where("folder LIKE ?", "Castanyada%").pluck(:name)
```
