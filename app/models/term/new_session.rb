# A session that a member adds to a term. The place, the questions and the ways to pay are those of the last one, and
# the price is the one that the member typed.
class Term::NewSession
  include ActiveModel::Model
  include ActiveModel::Attributes

  CARRIED_ON = %w[venue_id series_id places most_minors most_infants bands_without_place asks pay_later]
  # For the first one of all.
  AT_FIRST = {"asks" => %w[allergies children phone photos], "pay_later" => %w[cash]}
  CHILDREN = Rate::AGE_BANDS - %w[adult]

  attr_accessor :term
  attr_reader :activity

  attribute :title, :string
  attribute :starts_at, :datetime
  attribute :ends_at, :datetime
  attribute :price, :integer

  validates :title, :starts_at, :ends_at, :price, presence: true
  validates :title, length: {maximum: Edition::LONGEST_TITLE}
  validates :price, numericality: {greater_than_or_equal_to: 0}, allow_nil: true
  validates :ends_at, comparison: {greater_than: :starts_at, message: Activity.refusal(:before_start)}, if: -> { starts_at && ends_at }

  def starts_at=(value)
    super(time_in(value))
  end

  def ends_at=(value)
    super(time_in(value))
  end

  def self.last = Activity.of_terms.order(:starts_at, :id).last

  # With the price of the last one, to be read before it is sent.
  def self.for(term) = new(term:, price: last&.rates&.find { it.category.in? CHILDREN }&.price)

  def save(by:)
    return false if invalid?

    Activity.transaction do
      @activity = term.sessions.create!(kind_name: "session", starts_at:, ends_at:, responsible: by, sign_up_opens_at: (Time.current if starts_at.future?), test_data: term.test_data,
        rates_attributes: CHILDREN.each_with_index.to_h { |category, number| [number.to_s, {"category" => category, "price" => price}] },
        **AT_FIRST, **self.class.last&.slice(*CARRIED_ON).to_h)
      @activity.save_draft "ca", seen: nil, by:, title:, blocks: [{kind: "text"}]
      @activity.give_address
    end
  end

  private

  # A form sends the time of Tokyo and does not say so. The attributes of this class would take it for that of the server.
  def time_in(value) = Activity.type_for_attribute(:starts_at).cast(value)
end
