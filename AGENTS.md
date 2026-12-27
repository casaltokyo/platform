# Working on the Casal platform

## What never goes in

This repository becomes public with its whole history. Write every file, commit message, branch name and pull request as if it were public today. Never put in:

- personal data: a real name, email address, phone number, photo or message of anybody;
- secrets, in any form;
- where it runs: server names, addresses, ports, paths, or paths on your own machine;
- documents of the board, or anything exported from the old site;
- the name of any other project of the maintainers.

Test data uses invented people at `example.com`. `bin/privacy_check` refuses most mistakes, but not all of them. When it refuses something, take it out. Never use `--no-verify`. When CI refuses the text of a pull request, correct it, then close and reopen the pull request: a run that is repeated reads the old text. An address or number that is public on purpose goes in `config/privacy_allowlist.yml`.

| When | What is checked |
|---|---|
| Before a commit | The files in it, and its message |
| Before a push | The messages and files of the commits that leave. A push to `main` is refused |
| Before you create or edit a pull request or a comment | You run it: `printf '%s\n\n%s\n' "$title" "$body" \| bin/privacy_check --text` |
| In CI | Every tracked file, the commits and the text of the pull request, also after an edit, the message of a merge, and the history for secrets |

The private list of names is a file outside the repository, one name per line. Its path is in `CASAL_PRIVATE_NAMES`, or in git config: `git config casal.privateNames <path>`. In CI it is the secret `PRIVATE_NAMES`. Without it, the check says that the names were not checked: a maintainer then runs `bin/privacy_check`, `bin/privacy_check --commits origin/main..HEAD` and the check of the pull request's text before merging.

## Commands

| Command | What it does |
|---|---|
| `bin/setup` | Gems, git hooks, database, server |
| `bin/dev` | Server and Tailwind |
| `bin/ci` | Everything a pull request needs. The steps are in `config/ci.rb` |
| `bin/rails test`, `bin/rails test:system` | Tests; browser tests in headless Chrome |
| `bin/standardrb --fix` | Ruby style |
| `bin/herb analyze app` | Checks the templates |

`main` changes only through a pull request with green checks.

## Decisions that bind

- **One Rails application** on SQLite, with Solid Queue in the web process, Propshaft, importmap, Turbo, Stimulus, Tailwind 4, and Minitest with fixtures. There is no Node build.
- **Every table has a UUIDv7 key in a string column.** Only the tables of Solid Queue and Solid Cache keep their own keys. Never use `:uuid` on SQLite: it empties `db/schema.rb` without an error.
  - Write `type: :string` in every hand-written `t.references` and every `*_id` column, also in the migrations of gems. SQLite stores a UUID in an integer column as a wrong number and does not complain.
  - Use a join model with its own key, never `create_join_table`.
  - `insert_all` and `upsert_all` skip callbacks: give each row `id: SecureRandom.uuid_v7(extra_timestamp_bits: 12)`.
  - Public addresses show readable names, never an id. A link that grants something carries a separate secret.
- **Three families of controllers.** `Public` pages are cached at the edge and have no session. `Open` holds forms, payment and personal links. `Gestio` is the board's workspace. Every response is `no-store` unless a `Public` controller says otherwise.
- **An outside service sits behind one class in `app/gateways/`**, with a fake for development, tests and missing keys. No test calls a real service.
- **What must happen is a row in the main database with a state, and a job only carries it out.** The job queue is another file, so a save and its job are not one transaction.
- **Files are private by default.** A public file names its store. Active Storage's own addresses are off, because anybody with the link could open them: a controller that checks the session serves a private file.
- **AI writes proposals.** Nothing it writes is content until a person accepts it.
- **There are no passwords.** People sign in by email or with a passkey.
- **The site speaks Catalan and Japanese**, and every text a visitor sees exists in both. The workspace is in Catalan.
- **The server refuses to start without a database.** An empty one would replace the good copies. Only the workflow `first_boot.yml` creates it.
- **`config/deploy.yml` names no host, port or path of the server.** They come from the environment of the deploy.

## How a part is laid out

Several people build parts at the same time, so a part has files of its own instead of lines in shared ones:

| What | Where |
|---|---|
| Routes | `config/routes/<part>.rb`, loaded by itself |
| Translations | `config/locales/<part>.ca.yml` and `<part>.ja.yml` |
| Entry in the workspace's menu | `app/views/gestio/menu/_<part>.html.erb` |
| Fixtures | `test/fixtures/<table>.yml`, or `test/fixtures/<table>/<part>.yml` when several parts add rows to one table |

After a rebase, regenerate `db/schema.rb` with `bin/rails db:migrate` instead of merging it by hand.
