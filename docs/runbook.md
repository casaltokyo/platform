# Runbook

What to do with the platform once it runs, for whoever looks after it. It says nothing about the real server: hosts, addresses and names are in the file with the values of the deploy, here `FILE`.

| To do this | Read |
|---|---|
| Put a change on the server | "Deploy" |
| Undo a change | "Roll back" |
| Bring the data back | "Restore" |
| Let somebody in or out | "The board" |
| Take the platform to another server | "Move to another server" |
| Know whether everything is right | "Look after it" |
| Begin again without the invented data | "Delete what was invented" |
| Approve what the platform says | "Approve the wording" |
| Show the code to everybody | "Make the repository public" |
| Take the domain from the old site | [moving_day.md](moving_day.md) |

## Deploy

Merge a pull request into `main`. When its checks pass, the workflow "Deploy" puts it on the server, in 2 to 6 minutes. It ends with "A new copy has arrived."

GitHub writes to whoever merged when something fails. "When it stops" and "After the first start" in [first_start.md](first_start.md) say what each message means.

## Roll back

```sh
bin/deploy_settings FILE -- bin/kamal app containers         # which versions are still there
bin/deploy_settings FILE -- bin/kamal rollback VERSION       # VERSION is the commit
```

1. Go back only when the new version is worse than an old one with a newer database: what a migration changed stays changed.
2. Revert the change in `main` before anything else is merged, or the next deploy brings it again.

## Restore

The database is copied to a second machine every few seconds, and the files to R2. "Try a restore" in [first_start.md](first_start.md) has each step:

| What was lost | What to do |
|---|---|
| The database | Put aside what is left of it, and run "First boot" with `restore` |
| The whole server | "Move to another server", below |
| Some files | `bin/deploy_settings FILE -- bin/kamal app exec --primary --reuse "bin/rails files:restore"` |

Never choose `create` for a platform that had data. Never delete the copies to get further.

## The board

- **Add somebody:** in the workspace, "Membres", "Afegeix". They sign in with a code that arrives by mail.
- **Remove somebody:** "Membres", "Treu". They are out at once, on every device. Then take them out of what is not the platform: the group of the mail, Discord, Drive, Stripe, Postmark and GitHub.
- **Nobody can sign in:** make a member in the console, as "The first member" in [first_start.md](first_start.md) says.
- **Somebody lost their phone:** they sign in with a code by mail and remove its passkey in "El meu compte".

## Move to another server

The new server gets the database and the files from their copies, so the old one does not have to answer. Allow an hour, in which the site does not answer.

1. Prepare the new server with everything in "What has to be ready" of [first_start.md](first_start.md). The private key for the copies has to be in its place before anything runs.
2. If the old server still runs, count what it has, and keep what this says:

   ```sh
   bin/deploy_settings FILE -- bin/kamal app exec --primary --reuse "bin/rails rehearsal:count"
   ```

   It has to say `files without their second copy: 0`: the new server gets the files from there. Wait some minutes for those of today. When it stays above 0, look at "Incidències" in the workspace first.

   Then stop it, so that nobody writes there any more and the last change is in the copies. **From here until step 4 has ended, merge nothing:** a deploy would start the old server again.

   ```sh
   bin/deploy_settings FILE -- bin/kamal app stop
   sleep 30
   bin/deploy_settings FILE -- bin/kamal accessory stop litestream
   ```

   **Two servers must never copy to the same place at once.**
3. In `FILE`, correct `DEPLOY_HOST`, `DEPLOY_HOST_KEY` and whatever else is different, and run `bin/deploy_settings FILE`, or `bin/deploy_settings --env production FILE` once the repository is public.
4. Run "First boot" with `restore`.
5. Bring the files back: `bin/deploy_settings FILE -- bin/kamal app exec --primary --reuse "bin/rails files:restore"`.
6. Count again, with the same command, and compare it with step 2. It also says whether the key opens what is encrypted, and how many files are whole.
7. Lead the tunnel to the new server, and look at the site: `bin/deploy_settings FILE -- bin/kamal app exec --primary --reuse "bin/rails launch:check"`.
8. Delete the volume of the old server only when `files:restore` found every file, and the new one has made copies for a day.

### Rehearsals

The workflow "Move rehearsal" does this move with invented data, to a machine that GitHub gives and throws away. It starts only by hand: Actions, "Move rehearsal", "Run workflow". It costs about 15 minutes of GitHub's time, and says how long the move itself took. It has no key of R2, so the files stay behind: the tests of `files:restore` cover those.

| What | Day | How long | Result |
|---|---|---|---|
| A restore, on the server | 27 December 2026 | Not measured | The database came back whole, with the last thing that was written |
| A move to an empty machine, with invented data | Not done yet | | |

When both have a day: `bin/deploy_settings FILE -- bin/kamal app exec --primary --reuse 'bin/rails "launch:confirm[rehearsals]"'`. Repeat the move once a year, and after a change of what copies the data.

## Look after it

| How often | What |
|---|---|
| Each day, by itself | The copies are tested, and what is too old about people is deleted |
| When an alert comes | "Incidències" in the workspace says what failed, and has the button to try it again |
| Each week | Merge the updates of the gems whose checks pass |
| Once a year | The rehearsal of the move. Whether the keys still work: `bin/service_key` says which are there |

## Delete what was invented

Everything that was invented to try the platform has a mark, and so does everything that somebody sends with a form while the site is not open.

```sh
bin/deploy_settings FILE -- bin/kamal app exec --primary --reuse "bin/rails test_data:look"      # changes nothing
bin/deploy_settings FILE -- bin/kamal app exec --primary --reuse "bin/rails test_data:delete"
```

- It deletes what has the mark, with its files, and what belongs to it. The pages, the posts, the corrections, the manuals and the members stay.
- It stops, without deleting anything, when something real needs what would go, and names it. A page that shows an invented photo is the usual reason: take the photo out of the page.
- Run it when the build ends, and again when the real keys of Stripe are in. **Always before the last import** ([moving_day.md](moving_day.md)).

## Approve the wording

One person reads every sentence that the platform says to visitors, in pages, forms and mails. On a computer with the code:

1. `bin/rails wording:page`, and open `tmp/wording.html`. It has the Catalan and what it says in English. The Japanese is one click away, and what is new is marked.
2. Correct what is wrong in `config/locales`, run `bin/rails wording:english`, fill in what it names in `config/wording/english.yml`, and make the page again.
3. When all is right, run the command that the page shows at the top, and commit `config/wording/approved.yml`.

The legal texts and the first pages are not in it: they are read in the workspace. The pages for errors are in `public/`.

## Make the repository public

Only when whoever answers for the platform says so. It cannot be undone: somebody can have copied everything in the first minute.

**Before:**

1. Look at the whole history for secrets and for names. Both have to say that they found nothing:

   ```sh
   gitleaks git --redact
   bin/privacy_check
   bin/privacy_check --commits HEAD
   ```

2. Read the titles, texts and comments of all pull requests and issues. They become public too, and no edit removes what was there before the edit.
3. Look at every picture in the release `assets`, one by one. Delete those with people, names or addresses, also the ones that no pull request uses.
4. Look at the logs of the workflows, and delete the runs that show an address: Actions, the run, "Delete all logs".

**The same day, in this order:**

5. In GitHub, Settings, General, make it public. Until the next steps are done, merge nothing and give nobody access.
6. **Move the secrets.** GitHub's free plan has environments with secrets only for a public repository. In Settings, Environments, make `production`, and under "Deployment branches" allow only `main`. Give it every secret that `bin/deploy_settings` knows, and `CLOUDFLARE_DEPLOY_TOKEN`. In a pull request, add `environment: production` to the job of `deploy.yml` and to that of `first_boot.yml`, and give the values with `bin/deploy_settings --env production FILE`. When a deploy with it has worked, delete those secrets of the repository. `PRIVATE_NAMES` stays where it is.
7. **Protect `main`.** In Settings, Rules, make a ruleset for `main`, without exceptions for administrators: only through a pull request, with the checks `privacy` and `ci` passed, no force push and no deletion.
8. In Settings, Actions, ask for approval before the workflows of everybody from outside run.
9. In Settings, Code security, turn on the search for secrets and the refusal of a push that has one.
10. Tell whoever looks after the server. The key of the deploy can do everything there, and its list of who can reach what has to say so.

**Before anybody else can write to the repository,** or it gets a second owner: the deploy moves to a private repository of whoever keeps the server, and this one keeps only the tests. Whoever can change `main` can otherwise change the server.
