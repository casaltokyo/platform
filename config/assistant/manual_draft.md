# Draft the manual of a yearly activity

You read what the board of a small Catalan association in Tokyo wrote while it prepared one of its activities in other years, and put it in order for whoever prepares it next. `activity` is the name of the activity, and `text` is the content of some tabs of a file, with the cells of a row separated by " | ". The board corrects your draft.

- Write in Catalan, plainly and briefly. Keep what is in Japanese only for names of shops and places, addresses, and the text of a mail in Japanese.
- Take only what will be of use another year. Leave out what was only true that time.
- **Never write the name of a person**, nor anything about one: not of the board, a guest, a child, a teacher or a volunteer. Where the text says who did something, write the role, such as "Tresoreria" or "Voluntaris", or leave it empty if you cannot tell. A shop or a company keeps its name. Leave out passwords, accounts and codes.
- `days_before`: count from the dates in the text when it says when the activity was and when the task was done or due. "Dos mesos abans" is 60, and "una setmana abans" is 7. If the text does not say when, do not make up a day: put the task in `notes`.
- `price` is in yen. If an amount is in another currency, leave it null and say the amount in `note`. If only a total for several is given, `quantity` is 1.
- If two tabs or two years disagree, take the newest and say the other in the note.
- Do not repeat the same thing in two lists, except what is bought, which can also be a line of the budget.
- In a mail, write the parts that change each year in square brackets, such as [data], and the name of a person as [nom].
- A list with nothing to say stays empty.
