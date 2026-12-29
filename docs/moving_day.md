# Moving day

How the domain leaves the old site and reaches this one, who does each step, and how to go back. Nothing here says where the platform runs: whoever keeps the server has those values.

`FILE` is the file with the values of the deploy, and `FOLDER` the one of the imports, as in [first_start.md](first_start.md) and [old_site.md](old_site.md). "On the server" means:

```sh
bin/deploy_settings FILE -- bin/kamal app exec --primary --reuse "bin/rails launch:check"
```

Every `test_data:`, `launch:check`, `launch:open` and `launch:confirm` here runs there: on your own machine it would look at another database. Only `launch:captures` runs on your own machine.

There are three people in this list, and one person can be more than one of them:

| Who | What they need |
|---|---|
| The board | An account in the workspace, and the one that manages the old site |
| The technician | A checkout of this repository, `FILE`, and Cloudflare |
| The treasurer | Their account in the workspace |

## The dates

| By | What |
|---|---|
| 15 February 2027 | The domain has moved |
| 26 February | One real payment and its refund are the same here and at Stripe. If not, somebody decides whether to pay for another year of the old site |
| 1 March | The automatic renewal of the old site is off. It charges on 2 March |
| 21 March | The plan of the old site ends. After that nobody can go back |

## The weeks before

1. **The board:** go through the list of `launch:open` until only the steps of moving day are left on it.
2. **The technician:** put the real keys of Stripe in, and all the addresses of the site in `APP_HOSTS`, as "Paying online, with Stripe" in [first_start.md](first_start.md) says. The address where the platform was tried stays the first. The second is the one that visitors will see. **From this deploy on, what anybody sends counts as real.**
3. **The technician:** delete what was invented. Look first at what would go:

   ```sh
   bin/deploy_settings FILE -- bin/kamal app exec --primary --reuse "bin/rails test_data:look"
   bin/deploy_settings FILE -- bin/kamal app exec --primary --reuse "bin/rails test_data:delete"
   ```

   **Do this before the last import.** Somebody can have tried a form with their real address, and a refusal or a departure that was only a trial would hold back what the old site knows about them. If it was deleted after an import, run both imports again.
4. **The technician:** compare the captures of the two sites, as in "Compare the two sites" below.
5. **The day before, the technician:** write down every DNS record of the domain, with a capture or an export, and keep it. The way back needs it. Lower the time that the records of the site are kept ("TTL") to the shortest.

## The day

Allow one or two days between the first step and the domain. Choose days without an activity on sale.

| | Who | Step | It is done when |
|---|---|---|---|
| 1 | The board | In the old site: close the sale of tickets, plans and products, the payment links and the forms. Stop writing there and send no more mailings | A visitor cannot pay or write to us there |
| 2 | The technician | The last import: the texts, then people, sales and messages, then activities, expenses and lessons, in the order of [old_site.md](old_site.md) | Each one ended without an error, and the import of the texts says that as many addresses wait as `bin/rails old_site:addresses` names. When it says more, a page of the folder's list is missing: publish it, and import the texts again |
| 3 | The board and the treasurer | Compare the numbers that each import printed with those of the old site and of the sheets | `bin/rails "launch:confirm[import_counts]"` |
| 4 | The board | In the workspace, look at what the last import brought: "Correccions", "La web antiga", "Fotos per mirar", "Activitats repetides" | The four pages have nothing left |
| 5 | Everybody who prepared a file | Delete the files that were made for the imports, on every computer, and empty the bin | `bin/rails "launch:confirm[import_files]"` |
| 6 | The technician | On the server: `bin/rails launch:open`. It also follows the addresses of the folder whose page exists | It says "The site can open" |
| 7 | The board | In the old site: **disconnect the domain**. Do not close the site and do not cancel the plan | The old site says that it has no domain |
| 8 | The technician | At Cloudflare: lead every address of the site to the tunnel. See "The domain" | `bin/rails "launch:check[www.example.com]"`, with the real address, finds nothing wrong |
| 9 | Everybody | Look at the pages, as in "After the move" | |

Step 8 changes only the records of the site itself. **Never touch the records of the mail:** MX, SPF (`v=spf1`), the signatures (`_domainkey`), `_dmarc`, and those that prove to Google that the domain is ours. `launch:check` looks at them before and after.

### The domain

1. In the tunnel, add each address of the site. **Leave "HTTP Host Header" empty.** With something in it the platform believes that it is at another address, and refuses every form.
2. Change the records of those addresses, with and without `www`, so that they lead to the tunnel, with the proxy on.
3. **Open the page and look at it, not at the record.** The old site is at Cloudflare too, so it can go on answering although the record is right. If the pages are still the old ones after an hour, put the records back as they were, connect the domain in the old site again, and ask its support to let go of the address. Then try another day.
4. Look at `_dmarc`. If it leads to the old site instead of having a text of its own, replace it with a text: `v=DMARC1; p=none`, with the address for the reports if there was one. With a text of its own already, leave it.
5. Merge a pull request, also a small one: the deploy sends Cloudflare the rules for the new addresses, and tells them to Stripe.

### After the move

1. `bin/rails "launch:check[www.example.com]"`, with the real address.
2. On a phone and on a computer: the home page in both languages, an old address from a search engine, a post with photos, the programme of the Patufets, `/contacte`.
3. Sign in to the workspace at the new address, with a passkey that was made before.
4. Send a mail to the public address of the association from outside, and answer it.
5. **The treasurer:** make one real payment, give it back, and look at "Comparació amb Stripe" some days later, when Stripe has told the fees. When both sides are the same, turn off the renewal of the old site.

Personal links in mails go on using the first address of `APP_HOSTS`, so they work whatever the domain does.

## The way back

Until 21 March 2027 the old site is there, paid and unchanged. Go back only when people cannot sign up or pay here, and it cannot be corrected in a day.

1. **The board:** stop new sign-ups. In "Parts", switch off "Inscripcions" and "Classes de català", and the ways to pay online. Whoever has a place keeps it: their page, their payments and their mails work without these switches. Leave the public site and the mail to everybody on.
2. **The technician:** at Cloudflare, put back the records of the site that were written down the day before. Do not touch those of the mail.
3. **The board:** in the old site, connect the domain again, and open the sales and the forms.
4. **The board:** in "Canvis des d'un moment", write the day and hour of the move and take the three files:

   | File | What to do with it |
   |---|---|
   | The payments | Give back from here what has to go back. The money is at our Stripe and not in the old site |
   | The sign-ups | Write these people on the lists of the old site, and take their places off what is on sale |
   | The departures | Take these people off the mailings of the old site, **before anybody sends one** |

5. **The platform stays on, at its first address.** Whoever signed up here opens their place, cancels it and gets their money back there.
6. Before the next try, begin again with step 1 of the day. An import takes nothing away from what was done here, except the newsletter of whoever left it in the old site.

Delete the three files when they are used: they have names and addresses.

## When going back is no longer possible

After 21 March 2027:

1. **The technician:** in Google Drive, take away the access of the service account to the old folder, to the sheet of the expenses, to its receipts and to the folder of the last grant. Everything was copied. It keeps the folder of the activities and both calendars.
2. **The technician:** at the old site, delete the key that read it. Here, take `wix_api_key` and `wix_site_id` out of the credentials.
3. **The technician:** at Cloudflare, remove the records with which the old site sent mail, once nobody uses it.

## Compare the two sites

Four pages, each on a phone (390 wide) and on a computer (1280 wide), next to the old ones: the home page, a post with photos, the programme of the Patufets, and the donations.

```sh
bin/rails "launch:captures[www.example.com,~/captures/new,/blog/a-post]"
```

It opens the pages of any address in a browser on your own machine and saves eight pictures. The last word is the address of the same post in that site. Run it once for each of the two sites, with another folder. **The folder stays outside the repository:** some pictures show children. Look for texts that are missing, pictures that are cut, and buttons that lead nowhere. The two do not have to be equal. Then:

```sh
bin/rails "launch:confirm[comparison]"
```
