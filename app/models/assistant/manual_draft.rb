# The first draft of the manual of a yearly activity, from what the board wrote in other years. The answer has
# the form of Manual::Contents.
class Assistant::ManualDraft < Assistant::Task
  self.kind = :private
  self.fields = %i[activity text]
  self.longest_answer = 20_000

  # Empty and not null when there is none: a model takes only so many fields that can be null.
  text = ->(description) { {type: "string", description: "#{description} Empty if there is none."} }
  number = ->(description) { {type: %w[integer null], description:} }
  name = ->(description) { {type: "string", description: "#{description} At most 100 characters."} }
  list = ->(description, **properties) { {type: "array", description:, items: {type: "object", properties:}} }

  self.structure = Assistant::Structure.new(
    notes: text["What is worth knowing and fits in no list, in short lines. Also what has to be done when the text does not say when."],
    tasks: list["What has to be done.",
      name: name["What to do, beginning with a verb."],
      days_before: {type: "integer", description: "How many days before the activity. 0 is the same day, and less than 0 is after it."},
      role: text["Who does it, as a role and never as a name."],
      details: text["How, in one or two sentences."]],
    budget: list["What costs money.",
      name: name["What is paid."],
      price: number["Price of one, in whole yen, or null."],
      quantity: {type: "integer", description: "How many. 1 if the text does not say."},
      note: text["Anything else about it."]],
    shopping: list["What has to be bought.",
      name: name["What to buy."],
      quantity: {type: %w[number null], description: "How much, without the unit."},
      unit: text["Unit of the quantity, such as kg."],
      people: number["For how many people that quantity was enough. Null without a quantity."],
      note: text["Anything else about it."]],
    suppliers: list["Shops, companies and places.",
      name: name["Name of the shop, company or place."],
      supplies: text["What comes from there."],
      phone: text["Telephone, only digits and hyphens."],
      email_address: text["Email address."],
      link: text["Web address, beginning with https:// or http://."],
      note: text["Anything else about it."]],
    mails: list["Texts of mails that are sent every year.",
      name: name["What the mail is for."],
      days_before: number["How many days before the activity it is sent, or null if it is not said."],
      body_ca: text["The text in Catalan."],
      body_ja: text["The text in Japanese."]]
  )
end
