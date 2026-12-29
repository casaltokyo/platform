# People

**Contacts and families.** A `Contact` is one person, with one address for the mail (`email_address`) and any number of others that can sign in (`identities`).
- `Contact.for(address, name:, language:)` gives the person with an address, or a new one. It changes nothing of one who is here already, because an address that somebody types proves nothing. Of somebody signed in, `Current.identity.contact`.
- What a part keeps of a person `belongs_to :contact`, and `Contact` gets a `has_many` with `dependent:`. Then it moves by itself when the board joins two contacts (`Contact::Merge`), and the test that lists what moves asks for its name.
- A `Family` has adults (`contacts`) and `children`. `child.photos_allowed?` is no without an answer. Names are encrypted, so they are sorted and searched in memory: `Contact.in_order`, `Contact.search`, `Child.oldest_first`.
- `contact.refuses_photos?` asks for a refusal of that person or of any of their addresses. `PhotoRefusal` holds it with a `source`, and it stays when the contact is deleted.

**Legal texts and consents.** `LegalText` holds the four pages of the footer and the sentences of the forms and mails, each with editions. `LegalText.write_missing` writes those that are missing as drafts, from `config/legal_texts/`, at each start of the server. A change in these files reaches a text that is still a draft in both languages and that no member has saved (`LegalText.follow_files`), and no other. The registered address that the board saves fills its gap in every draft, and leaves its author as it was. What is in square brackets is a gap, and a text with one cannot be published. A sentence holds only text blocks, which `block_kinds` says.
- A form asks with `questions = Consent.missing(:data_abroad, contact:, language:)`, shows them with `render "open/consents/fields", questions:`, and keeps them with `Consent.give(contact, questions, answer: params[:consent], form: "sign_up")`, which is false when the box is empty or a text has changed. All the questions of a form have one box. Pass `proven: false` when the contact was found by an address that somebody typed: that consent never answers for its owner. A sentence beside a button, without a box, is `Consent.question(:newsletter)`. Ask `Consent.published?` before showing either. Pass `contact:` only for somebody signed in.
- A consent points at the editions that were read, and counts while these are the published ones. It raises `Consent::NotPublished` while the board has not published the text.
- A new sentence is a purpose in `LegalText::SENTENCES`, its texts in `sentences.yml` and its name under `gestio.legal_texts.purposes`.

**Personal links.** For somebody without an account who does one task: `PersonalLink.create!(task: "teacher_sheet", subject: session, person: "Dolors", expires_at: 1.day.from_now)`, made in the workspace, and `teacher_sheet_url(secret: link.secret)`. The controller says `opened_by_personal_link "teacher_sheet"`, has the link in `@personal_link`, and its forms send `secret` again. `link.cancel(by: Current.member)` stops it at once; the page of the workspace where the link is made also shows the button to cancel it. The parameter must be called `secret` and stay out of the path (`get "sheet"`, not `get "sheet/:secret"`), which keeps it out of the application's log. A proxy in front can still write whole addresses in its own log, so every link has an `expires_at`: as near as the task allows.

**The first member** comes from the console of the server, `bin/kamal console`, which needs the values of the deploy (`docs/first_start.md`):

```ruby
Member.create! name: "Anna Prova", email_address: "anna@example.com"
```

The others are added in the workspace, under "Membres".
