# What the kind of an activity decides. Everything else asks here, and never which kind it is.
#
# sign_up says when people sign up: always, if_wanted (the activity says so), or never. payment says
# whether it can have a price, and price_needed whether it must. newsletter says who is told:
# everybody, only its own list, or nobody. calendar says who sees it there.
# recap says whether the board is asked how it went: of one session among many, nobody is.
# grant_line is where its expenses usually go: a standing one says it by its purpose. in_terms says whether it can be a
# session of a term of the Patufets.
class Activity::Kind < Data.define(:name, :page, :sign_up, :payment, :price_needed, :newsletter, :social_drafts, :calendar, :recap, :grant_line, :in_terms)
  ALL = [
    new(name: "paid", page: true, sign_up: :always, payment: true, price_needed: true, newsletter: :everybody, social_drafts: true, calendar: :public, recap: true, grant_line: "L2", in_terms: false),
    new(name: "free", page: true, sign_up: :if_wanted, payment: false, price_needed: false, newsletter: :everybody, social_drafts: true, calendar: :public, recap: true, grant_line: "L2", in_terms: false),
    # One of many, such as a class for children or a book club. People sign up for each.
    new(name: "session", page: true, sign_up: :always, payment: true, price_needed: false, newsletter: :own_list, social_drafts: false, calendar: :public, recap: false, grant_line: "L3", in_terms: true),
    # From its first day to its last. People sign up once for all of them.
    new(name: "course", page: true, sign_up: :always, payment: true, price_needed: false, newsletter: :own_list, social_drafts: false, calendar: :public, recap: true, grant_line: "L3", in_terms: false),
    # A meeting of the board, or a date to avoid.
    new(name: "internal", page: false, sign_up: :never, payment: false, price_needed: false, newsletter: :nobody, social_drafts: false, calendar: :board, recap: false, grant_line: "L1", in_terms: false),
    # Without a date, for what belongs to a whole grant year.
    new(name: "standing", page: false, sign_up: :never, payment: false, price_needed: false, newsletter: :nobody, social_drafts: false, calendar: :nobody, recap: false, grant_line: nil, in_terms: false)
  ].index_by(&:name)

  class << self
    def named(name) = ALL.fetch(name)
    def names(&) = ALL.values.select(&).map(&:name)
  end

  def page? = page
  def payment? = payment
  def price_needed? = price_needed
  def recap? = recap
  def in_terms? = in_terms
  def dated? = name != "standing"
end
