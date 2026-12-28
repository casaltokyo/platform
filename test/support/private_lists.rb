require_relative "old_site"

# Invented lists of the shape that the old site gives to the private import.
module PrivateLists
  include ActiveJob::TestHelper
  include OldSite

  private

  def old_contact(id, name = "Prova #{id}", email: "#{id}@example.com", state: "SUBSCRIBED", delivery: "VALID", labels: [], phone: nil, locale: nil, others: [])
    first, last = name.to_s.split(" ", 2)
    {"id" => id, "info" => {"name" => {"first" => first, "last" => last}.compact, "emails" => {"items" => [*([email] if email), *others].map { {"email" => it} }}, "phones" => {"items" => phone ? [{"phone" => phone}] : []}, "labelKeys" => {"items" => labels}, "locale" => locale},
     "primaryEmail" => ({"email" => email, "subscriptionStatus" => state, "deliverabilityStatus" => delivery} if email)}.compact
  end

  def in_yen(amount) = {"amount" => amount.to_s, "currency" => "JPY"}

  def old_ticket(name = "Adult 大人", price = 5000, guest: nil, **more) = {"name" => name, "price" => in_yen(price), "guestFullName" => guest, **more.stringify_keys}

  def old_order(id, event, tickets: [old_ticket], total: tickets.sum { it.dig("price", "amount").to_i }, status: total.zero? ? "FREE" : "PAID", contact: nil, email: "#{id}@example.com", at: "2025-11-20T01:00:00Z", method: "creditCard", payment: "pay-#{id}")
    {"orderNumber" => id, "eventId" => event, "contactId" => contact, "created" => at, "firstName" => "Compra", "lastName" => id, "email" => email, "status" => status, "method" => method,
     "totalPrice" => in_yen(total), "paymentDetails" => {"transaction" => {"transactionId" => payment}}, "tickets" => tickets}
  end

  def old_plan(id, title = "5 classes", price: 9000, contact: nil, status: "PAID", at: "2025-10-10T01:00:00Z", **more)
    {"id" => id, "planName" => title, "wixPayOrderId" => "wix-#{id}", "buyer" => {"contactId" => contact}, "status" => "ACTIVE", "lastPaymentStatus" => status, "planPrice" => price.to_s, "createdDate" => at, **more.stringify_keys}
  end

  def old_shop_order(id, *names, total: 3000, status: "PAID", contact: nil, at: "2025-11-01T01:00:00Z")
    {"id" => id, "createdDate" => at, "paymentStatus" => status, "status" => "APPROVED", "priceSummary" => {"total" => {"amount" => total.to_s}}, "lineItems" => names.map { {"productName" => {"original" => it}} },
     "buyerInfo" => {"contactId" => contact, "email" => "#{id}@example.com"}, "billingInfo" => {"contactDetails" => {"firstName" => "Compra", "lastName" => id}}}
  end

  def old_payment(id, amount = 5000, status: "APPROVED", at: "2025-11-20T01:01:00Z", order: "wix-order-of-#{id}", **more)
    {"transactionId" => id, "status" => status, "createdAt" => at, "amount" => in_yen(amount), "order" => order.is_a?(Hash) ? order.deep_stringify_keys : {"id" => order}, **more.deep_stringify_keys}
  end

  def old_message(id, text = "Bon dia", seen: true, email: "#{id}@example.com", at: 1.month.ago.iso8601, **more)
    {"id" => id, "formId" => "form", "seen" => seen, "createdDate" => at, "submissions" => {"first_name_1a" => "Prova", "last_name_1a" => "Missatge", "email_1a" => email, "long_answer_1a" => text}.merge(more.stringify_keys).compact}
  end

  CENSUS = %w[when email email_2 language parent phone photos child_1 birth_date_1 allergies_1 child_2 birth_date_2 allergies_2 child_3 birth_date_3 allergies_3]

  def table(columns, *rows) = [columns, *rows.map { |row| columns.map { row[it.to_sym] } }].map { "#{it.join("\t")}\n" }.join
  def census(*answers) = {"census.tsv" => table(CENSUS, *answers)}

  def import_private(files: {}, test_data: false, **lists)
    Fake::WixGateway.private_lists = {contacts: [], labels: Fake::WixGateway::LABELS, email_subscriptions: lists.fetch(:contacts, []).filter_map { it["primaryEmail"] }.uniq { it["email"] }, event_orders: [], plan_orders: [], shop_orders: [], payments: [], submissions: [], **lists}
    in_folder(files) { |folder| Wix::Private::Importer.new(gateway: WixGateway.current(part: nil), folder:, test_data:).run }
  end

  def there(kind, id) = ImportedRecord.find_by!(outside_id: "#{kind} #{id}").record

  def assert_stops_privately(message, &)
    kept = -> { [Contact, Family, Booking, PastSale, Payment, Conversation, Subscription, ImportedRecord].sum(&:count) }
    error = assert_no_difference(kept) { assert_raises(Wix::Counted::Stopped, &) }
    assert_match message, error.message
    assert_nil error.cause
    assert_no_match(/@|Prova|Compra/, error.message)
  end

  # Every part is on in the tests. files is for an import with files, whose copies go to R2.
  def assert_nothing_leaves(calendars: false, files: false, &)
    works = Rails.root.glob("app/models/**/*.rb").filter_map { it.relative_path_from(Rails.root.join("app/models")).to_s.delete_suffix(".rb").delete_prefix("concerns/").camelize.constantize }
      .select { it.is_a?(Class) && it < ApplicationRecord && it.include?(Claimable) }.excluding(Payment, Refund, GoogleCalendar, *(StoredFile if files))
    assert_includes works, SuppressionUpdate
    told = [*works, Task, BoardNotice, Booking::Message, Message::Dispatch, Proposal, Reimbursement, Incident, AccessCode]
    clear_enqueued_jobs
    ActionMailer::Base.deliveries.clear
    assert_no_difference(told.uniq.map { |model| -> { model.count } }, &)
    assert_empty enqueued_jobs.pluck("job_class") - ["EdgePurgeJob", ("CarryOutJob" if calendars), *(%w[StoredFileJob CarryOutJob] if files)]
    assert_empty ActionMailer::Base.deliveries
    gateways = Rails.root.glob("app/gateways/fake/*_gateway.rb").map { "Fake::#{it.basename(".rb").to_s.camelize}".constantize }.excluding(Fake::WixGateway)
    assert_includes gateways, Fake::PostmarkGateway
    assert_empty gateways.select { it.sent.any? }
    assert_empty [Payment, Refund].flat_map { it.where.not(state: "done").to_a }
  end
end
