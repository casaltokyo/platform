require "support/sample_photos"

# Expenses on 1 December 2026, in the grant year of the fixtures.
module SampleExpenses
  include SamplePhotos

  TODAY = Time.zone.local(2026, 12, 1, 12)

  def before_setup
    super
    travel_to TODAY
  end

  private

  def receipt(...) = upload(draw(...))

  def pdf(name = "rebut.pdf") = upload(in_file(name) { |path| File.binwrite path, "%PDF-1.4\n%%EOF" }, name:)

  def draft(file = nil, by: members(:anna)) = Expense.begin_with(file, by:)

  def filled(**fields)
    {activity_choice: "running", total: 1_100, issued_on: Date.new(2026, 11, 20), supplier: "Botiga de prova", description: "Gots i plats de paper", payment_method: "own_pocket", **fields}
  end

  def sent(file = nil, **fields)
    draft(file).tap { assert it.submit(seen: it.version, **filled(**fields)), it.errors.full_messages.to_sentence }
  end

  def approved(file = nil, **fields)
    sent(file, **fields.slice(*filled.keys)).tap do |expense|
      assert expense.approve(by: members(:bernat), seen: expense.version, **fields.except(*filled.keys)), expense.errors.full_messages.to_sentence
    end
  end

  def outside_link(person: "Dolors", entity: outside_entities(:friends))
    entity.personal_links.create!(task: OutsideEntity::LINK_TASK, person:, added_by: members(:anna), expires_at: OutsideEntity.links_end_at)
  end

  def sent_from_outside(file = receipt(60, 40), personal_link: outside_link, **fields)
    Expense.begin_with(file, personal_link:).tap do |expense|
      assert expense.submit(seen: expense.version, **filled(activity_choice: "", **fields).except(:payment_method)), expense.errors.full_messages.to_sentence
    end
  end

  def read_by_assistant
    expense = nil
    perform_enqueued_jobs { expense = yield }
    Expense.find(expense.id)
  end

  def activity_on(date, title, **)
    Activity.create!(kind_name: "free", starts_at: date.in_time_zone + 10.hours, ends_at: date.in_time_zone + 12.hours, **).tap do |activity|
      activity.save_draft("ca", seen: nil, by: nil, title:, blocks: [])
      activity.current_editions.reset
    end
  end

  def answer(**fields) = Fake::OpenRouterGateway::INVENTED["receipt_reading"].merge(fields).stringify_keys
end
