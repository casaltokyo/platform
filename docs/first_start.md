# The first start

How the platform starts for the first time on a new server, and what to do when a step stops. The workflow "Rehearsal" runs these same steps, except bringing back the files from R2, against an invented server whenever the image or the deploy changes.

This file says nothing about the real server. Whoever keeps it has the values.

## What has to be ready

| What | Where it comes from |
|---|---|
| A server with Docker, a user `deploy` that may use it, and Kamal's proxy already running | Whoever keeps the server |
| A login on another machine for the copies of the database, and its private key on the server | The same |
| An address that reaches the proxy | The same |
| A key for `deploy`, made only for this. Its public half is on the server | Made for this deploy |
| `config/master.key` | Whoever made the credentials |

## 1. Give GitHub the values

Write them in a file outside the repository, one `NAME=value` per line and without quotes. `NAME=file:/some/path` takes the content of a file, which is how a key of several lines goes in.

| Name | What it is |
|---|---|
| `APP_HOSTS` | The addresses of the site, with commas and without spaces. The first is the one in mails |
| `DEPLOY_HOST`, `DEPLOY_SSH_PORT` | Where SSH reaches the server |
| `DEPLOY_HOST_KEY` | The server's public host key: type and key, as in its `ssh_host_ed25519_key.pub` |
| `SSH_PRIVATE_KEY` | The private half of the key of `deploy` |
| `RAILS_MASTER_KEY` | `file:config/master.key` |
| `MAIL_ALLOW_LIST` | Who can get mail before the site opens |
| `REGISTRY_PORT` | A port that is free on the server, for sending the image |
| `METRICS_BIND_IP`, `METRICS_PORT`, `LITESTREAM_METRICS_PORT` | Where the figures are read. The address must be a private one |
| `LITESTREAM_SFTP_HOST`, `LITESTREAM_SFTP_USER`, `LITESTREAM_SFTP_HOST_KEY` | The machine of the copies with its port, the login there, and its public host key |
| `LITESTREAM_REPLICA_ROOT` | The folder of the copies, as that login sees it |
| `LITESTREAM_SSH_KEY_HOST_PATH` | Where the key for the copies is on the server |

```sh
bin/deploy_settings --check ~/casal-deploy.txt   # only compares the names
bin/deploy_settings ~/casal-deploy.txt           # gives them to GitHub
```

They go to the environment `production` of the repository, which only `main` can use ("What protects the repository" in [runbook.md](runbook.md)). It prints names and never values. Keep the file where you keep passwords: the console and the steps below need it too.

## 2. Start

1. In GitHub: Actions, "First boot", "Run workflow", on `main`. For "If the server has no database", choose `create`.
2. It takes 5 to 10 minutes. It ends with "A new copy has arrived."
3. Open the site's address with `/entra` at the end. The form for signing in answers. The home page says "not found" until the board switches the public site on.

The keys of the outside services can be missing: their parts are off, no mail leaves, and uploaded files have no second copy.

## 3. The first member

```sh
bin/deploy_settings ~/casal-deploy.txt -- bin/kamal console
```

```ruby
Member.create! name: "Anna Prova", email_address: "anna@example.com"
```

Until Postmark's real key is in (see "The mail, before Postmark's real key"), the mail with the code reaches nobody. Ask for a code at `/entra`, leave that page open, and read the code in the console within 15 minutes:

```ruby
AccessCode.order(:created_at).last.code
```

With no key at all, each code asked for this way also leaves an incident in the workspace, because its mail failed. Close it there.

## 4. Try a restore

Do this before the platform has anything that matters. First see that the member is in the copies: wait half a minute after creating it. The uploaded files stay where they are.

```sh
bin/deploy_settings ~/casal-deploy.txt -- bash
```

In that shell, which has the values, stop everything and put the database aside:

```sh
bin/kamal app stop
bin/kamal accessory stop litestream
bin/kamal server exec "docker run --rm --user 0:0 --volume casal_storage:/rails/storage --entrypoint bash localhost:$REGISTRY_PORT/casal:latest -c 'mkdir /rails/storage/before && mv /rails/storage/production* /rails/storage/.production* /rails/storage/before'"
```

Then run "First boot" and choose `restore`. The member is there: `Member.count` in the console.

Only then delete what was put aside, in the same shell. A restore that finds something of an old database leaves it in `before-` and a number, and this deletes that too:

```sh
bin/kamal server exec "docker run --rm --user 0:0 --volume casal_storage:/rails/storage --entrypoint bash localhost:$REGISTRY_PORT/casal:latest -c 'rm -r /rails/storage/before*'"
```

**When the server itself is lost:** prepare the new one as in "What has to be ready", with the private key for the copies in its place before anything runs. In the file with the values, correct `DEPLOY_HOST`, `DEPLOY_HOST_KEY` and whatever else is different, and run `bin/deploy_settings` again. Then run "First boot" with `restore`. That brings back the database, and the database knows which files there were. Bring the files back too:

```sh
bin/deploy_settings ~/casal-deploy.txt -- bin/kamal app exec --primary --reuse "bin/rails files:restore"
```

It needs the four keys of R2 in the credentials. It says how many files came back, and names those that R2 does not have either. When it stops halfway, run it again. Until it is done, pages show without their pictures.

Merge nothing into `main` while you restore: that would start a deploy in the middle.

The job queue starts empty after a restore. What must happen is in the main database, and is taken up from there within a minute.

## When it stops

Everything can be run again. A step that was done is not done twice, and an existing database is never touched.

| What the run says | What it means | What to do |
|---|---|---|
| `The secret X is missing` | GitHub does not have it. Nothing was touched | `bin/deploy_settings` |
| `main has a newer commit…` | An old run was repeated. Nothing was touched | Start a new one |
| `RAILS_MASTER_KEY does not open…` | It is the key of something else. Nothing was touched | Correct it and send it again |
| `HostKeyMismatch` or `Host key verification failed` | The server has another key than `DEPLOY_HOST_KEY` | Compare with the server itself, not over the network. Do not go on until they agree |
| `AuthenticationFailed` or `Permission denied (publickey)` | `deploy` does not know the key | Put its public half on the server |
| `Timed out waiting for port forwarding` | `REGISTRY_PORT` is taken on the server | Choose another |
| `There is no database and there are no copies…` | `stop` or `restore` was chosen, and the list of copies is empty | Choose `create` only if there never was a database. An empty list can also mean that the disk of the copies is away |
| `There is no database, but there may be copies of one…` | There were data | Choose `restore`. Never delete the copies to get further. If the lines below it are no list of copies, solve that first |
| An error of Litestream that names `sftp_key` | The private key for the copies was not on the server, and Docker made a folder in its place | Delete that folder on the server, put the key there and start again |
| Another error of Litestream before that line | The machine of the copies did not answer, or refused the login | Correct it. No database was created |
| `kamal-proxy version … is too old` | The proxy of the server is older than Kamal wants | Whoever keeps the server updates it. That stops every site there for some seconds |
| `Deploy lock already in place` | A run was cut halfway | When no other run is going: `bin/deploy_settings FILE -- bin/kamal lock release` |
| `target failed to become healthy` | The application did not start | Its last lines are in the run. The version before, if there is one, goes on answering, but the database may be changed already |
| `After two minutes there is no new copy…` | The site answers, but nothing is copied | `bin/deploy_settings FILE -- bin/kamal accessory logs litestream`. Enter nothing until this is solved |

## Going back

- **To the version before:** `bin/deploy_settings FILE -- bin/kamal rollback VERSION`, where VERSION is the commit. `bin/kamal app containers` lists those that are left. A database that a newer version has changed stays changed.
- **To nothing, while there is only invented data:** `bin/deploy_settings FILE -- bin/kamal app remove` and `bin/kamal accessory remove litestream`, the same for `prometheus-exporter`. Then whoever keeps the server deletes the volume `casal_storage` and the folder of the copies. With both gone, the first start begins again. Do not use `bin/kamal remove`: it also removes the proxy, which other sites on the server may use.

## The keys of the outside services

They are in `config/credentials.yml.enc`, and only `config/master.key` opens it. The keys that encrypt the names of people and the data of children are there too: if both are lost, no copy of the database gives that data back. When you have copied a key from the page of its service:

```sh
bin/service_key                                                 # lists the names, and which are missing
bin/service_key postmark_api_token                              # asks for it, and does not show what you paste
bin/service_key google_service_account=file:~/account.json      # takes a file, for a key of several lines
```

A key that is there already is replaced. Several names in one command are asked for in turn. Delete the file of the last example afterwards.

Then commit `config/credentials.yml.enc` on a branch and open a pull request, one at a time: two that change this file cannot be merged. The server has the key when the deploy of that merge has ended. Then the board can switch the part on in the workspace.

### The mail, before Postmark's real key

Until the Casal has its account, `postmark_api_token` holds `POSTMARK_API_TEST`. This is the public test token of Postmark's documentation and no secret. Postmark says yes to every mail and delivers none, so the board can switch on the public site and the sign-ups and try them, but **nobody gets a mail, and nothing in the workspace says so**: not the code to sign in, not the confirmation of a sign-up. Replace it with the real key before the site opens:

```sh
bin/service_key postmark_api_token
```

### The newsletter, at Postmark

1. Ask Postmark's support to allow "Custom" unsubscribe handling for the account: people leave the newsletter on our own page. Without it Postmark refuses the next step.
2. Before the part "Butlletí" is switched on, with `postmark_api_token` and `postmark_webhook_password` on the server and the site answering at its address:

```sh
bin/deploy_settings FILE -- bin/kamal app exec --primary --reuse "bin/rails newsletter:prepare_postmark"
```

**Do not put `postmark_webhook_password` in while `postmark_api_token` is still the test token.** Without that password the part cannot be switched on. With it, an issue would count as sent to people who never got it, and they could not get it afterwards.

It makes a stream for each subject and the webhook of each one, says what it did, and can be run again. Run it again whenever `postmark_webhook_password` changes, or what Postmark tells is refused. The webhook of the stream `outbound`, for the other mails, is made in Postmark's own pages: its address is `/hooks/postmark`, with "Bounce" and "Spam complaint" ticked and the same password.

3. In the workspace, write the address of the association under "Adreça registrada". No issue leaves without it.

### The second copy of the files, in R2

R2 keeps a second copy of every uploaded file, also of receipts and of the originals of photos. **Before its keys go in, see that the bucket has no public address:** no domain of its own, and no `r2.dev`. Nothing in the application can check that.

`r2_account_id` and `r2_bucket` are in the credentials already. The other two:

```sh
bin/service_key r2_access_key_id r2_secret_access_key
```

Files that were uploaded before are copied after "Torna-ho a provar" in the incident of the workspace.

### The two calendars of Google

Somebody of the Casal owns both calendars, not the service account: one that belongs to a service account can never be handed over.

1. In Google Calendar, create two calendars, one public and one for the board, with the time zone of Tokyo.
2. In the settings of the public one, under the access permissions, make it available to the public with all the details of the events. Never do that with the other one.
3. In both, share with the address of the service account (`client_email` in its file) with the permission to make changes to events. Its project needs the Google Calendar API enabled.
4. Copy the "Calendar ID" of each, under "Integrate calendar", and put the keys in:

```sh
bin/service_key google_service_account=file:~/account.json google_public_calendar_id google_board_calendar_id
```

5. Try them, from the same checkout. It writes one invented event in each calendar, changes it, removes it and says each step. See that "public" has the name that you gave to the public calendar: with the two keys exchanged, everybody would read what is of the board.

```sh
bin/rails calendars:try
```

After the deploy, switch on "Calendaris de Google" in the workspace. Within a minute or two every activity from 2026 on is there, and "Calendaris de Google" under "Activitats" says so. On `/calendari`, see that the button of Google opens the public calendar.

### Paying online, with Stripe

Begin with the test keys, while nobody can come to the site. In the pages of Stripe, in the test mode:

1. Create a webhook to `https://` and the first address of `APP_HOSTS`, and `/hooks/stripe` at the end, with the events `payment_intent.succeeded`, `payment_intent.payment_failed`, `refund.updated` and `refund.failed`. That address stays when the site moves.
2. Put the three keys in. `stripe_webhook_secret` is the signing secret of that webhook:

```sh
bin/service_key stripe_publishable_key stripe_secret_key stripe_webhook_secret
bin/rails payments:try    # with these keys, takes, ends and gives back invented payments
```

3. PayPay needs that Stripe accepts it for the account first. Switch its part on only then.
4. Publish the legal texts "Correu quan un pagament arriba i ja no queden places" and "Nom, adreça i telèfon del Casal als documents de pagament", in both languages. Without the first, nobody can sign up for what costs money while a part of paying online is on. Without the second nobody ever can, however it is paid.
5. After the deploy, switch on "card_payments" in the workspace. Each deploy tells Stripe the addresses of the site, without which Apple Pay and Google Pay do not show.
6. Pay for a place with the card 4242 4242 4242 4242, give it back, and open "Comparació amb Stripe" under "Diners", with the days since you began. It says that both sides are equal, except for what `payments:try` paid: that is only at Stripe, and each of those is shown. Then make a payment in Stripe's own pages: it is one more that only Stripe has. A fee that Stripe has not told yet is shown until it comes.

The part does not go on, and the server does not start, with test keys once the public site and the mail to everybody are on, nor with the real keys while `APP_HOSTS` has only one address. To open: switch the parts of paying online off, put the real keys in with a webhook made in the live mode, deploy with both addresses, and switch them on again.

### The bot of the board, on Discord

The bot writes in one channel of the server of the board, takes receipts, and lets members approve expenses. In Discord, somebody who can manage that server:

1. Turn on "Developer Mode" in the advanced settings of Discord. A right click on a channel then offers "Copy Channel ID". Copy that of the channel of the board, which only the board can read, and that of another one for trying.
2. In Discord's Developer Portal, create an application. "General Information" has its "Application ID" and its "Public Key".
3. Under "Installation", choose only "Guild Install" and no install link. Under "Bot", switch "Public Bot" off, so that nobody else can add it, and leave the three "Privileged Gateway Intents" off. "Reset Token" shows the token of the bot, once.
4. Under "OAuth2", make an address with the scopes `bot` and `applications.commands` and the permissions "View Channels" and "Send Messages". Nothing else. Open it, choose the server of the board and accept.
5. If a channel is private, add the bot to it, in the permissions of the channel.
6. Put the four keys in, and wait for the deploy of that merge:

```sh
bin/service_key discord_application_id discord_public_key discord_bot_token discord_channel_id
```

7. In "General Information" of the portal, write the "Interactions Endpoint URL": `https://` and the first address of `APP_HOSTS`, and `/hooks/discord` at the end. Discord tries it before it saves it. When it refuses, the public key on the server is not that of this application, or Cloudflare stops the call.
8. Try the bot, with the identifier of the channel for trying. It registers the commands of the bot in that server and writes one message in that channel. Run it again whenever a change of the application says so:

```sh
bin/deploy_settings FILE -- bin/kamal app exec --primary --reuse "bin/rails 'discord:try[CHANNEL_ID]'"
```

9. Switch on "Discord" in the workspace. What happened in the last day is sent then, and nothing older.
10. Each member opens "Discord" under "Configuració", asks for a code and writes it in the channel of the board, where nobody else sees it. Without that the bot does not know who they are.

The part cannot be switched on, and the server does not start with it on, while one of the four keys is missing. In the privacy policy, fill in where Discord keeps its data.

### The folders of the activities in Drive

Each activity gets a folder in the shared drive, with a copy of the photos that people send. It needs `google_service_account`, the same as the calendars, and `google_activities_folder_id`.

1. In the project of the service account, enable the Google Drive API.
2. In a shared drive, choose the folder that holds those of the activities, and share it with the address of the service account as a content manager. In a folder of somebody's own drive the copies fail, because a service account has no space of its own there.
3. Its identifier is the last piece of its address. Put it in the credentials:

```sh
bin/service_key google_activities_folder_id
```

Within a minute or two of the deploy each activity that is still to come has its folder. A folder that somebody made before by hand is not taken over: move what is in it.

### The old site

`wix_api_key` and `wix_site_id` bring the texts, and later the people, sales and messages. Other commands bring the activities and expenses of the board's sheets. `docs/old_site.md` has them all, what the key has to read, and the files that somebody exports by hand because the key cannot read them.

### Files of Drive for the manuals

The board can begin a manual from a spreadsheet or a document of Google. It needs `google_service_account`, the same as the calendars, and `openrouter_api_key`.

1. In the project of the service account, enable the Google Sheets API and the Google Docs API.
2. Share each file with the address of the service account, only to read it. The page of the manual shows that address.

To try it, open a manual in the workspace and give it the link of a file with invented data.

## Later: the key for Cloudflare's settings

There are two keys, so that a hole in the site cannot change the zone:

| Key | Where | Permissions, on this zone only |
|---|---|---|
| `cloudflare_api_token` | The encrypted credentials | Cache Purge |
| `CLOUDFLARE_DEPLOY_TOKEN` | The environment of the deploy. It never reaches the server | Cache Settings Write, Zone Settings Write, Bot Management Write |

Cloudflare's forms can say "Edit" for "Write" and "Cache Rules" for "Cache Settings".

Add the second one to the file and run `bin/deploy_settings` again. Until then each deploy says that it skipped Cloudflare.

## After the first start

Each merge into `main` deploys itself when its checks pass (`.github/workflows/deploy.yml`), in 2 to 6 minutes. In GitHub: Actions, "Deploy". A run that ends well says "A new copy has arrived.", and has a notice about each of the two steps for Cloudflare.

- **The checks of `main` failed:** nothing is deployed. Correct it with another merge. If the failure had nothing to do with the change, repeat the failed job of "CI": the deploy follows when it passes. If it does not, "First boot" with `stop` does the same.
- **The deploy failed:** GitHub writes to whoever merged. "When it stops" says what each message means, and "Re-run failed jobs" begins the deploy again. What stopped before the new version answered left the one before in its place, but the database may be changed already. Some pages of the old version can then fail: correct the new one and merge it, instead of going back. If the last lines are about `post-deploy`, the copies or Cloudflare, the new version is there already: correct it, or go back as above.
- **You went back to the version before:** the next merge deploys what is in `main` again. Revert the change there first.
