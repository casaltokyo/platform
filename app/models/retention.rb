# What leaves by itself, and when. The privacy policy promises these times, so a change here is a change there too.
# Each rule is a method of the model that says how many it was, and RetentionJob runs all of them each night. The table
# in AGENTS.md says what holds something about a person.
module Retention
  # Who came to what, and what was needed for it.
  PARTICIPATION = 3.years

  RULES = {
    access_codes: -> { AccessCode.forget_old },
    allergies: -> { Attendee.forget_old_allergies },
    bookings: -> { Booking.forget_old },
    changes_exports: -> { ChangesExport.forget_old },
    contact_messages: -> { ContactMessage.forget_old },
    conversations: -> { Conversation.forget_old },
    discord_link_codes: -> { DiscordLinkCode.forget_old },
    discord_receipts: -> { DiscordReceipt.forget_old },
    donations_unpaid: -> { Donation.forget_old },
    guest_exports: -> { GuestExport.forget_old },
    lesson_packs: -> { LessonPack.forget_old },
    manual_sources: -> { ManualSource.forget_abandoned },
    newsletter_deliveries: -> { NewsletterIssue::Delivery.forget_old },
    notice_deliveries: -> { GuestNotice::Delivery.forget_old },
    passkey_challenges: -> { PasskeyChallenge.forget_old },
    past_sales: -> { PastSale.forget_old },
    personal_links: -> { PersonalLink.forget_old },
    photo_refusals_lifted: -> { PhotoRefusal.forget_lifted },
    photo_senders: -> { PhotoSender.forget_old },
    purges: -> { EdgeRequest.forget_finished },
    sessions: -> { Session.forget_old },
    subscription_requests: -> { SubscriptionRequest.forget_old },
    subscriptions: -> { Subscription.forget_old },
    ticket_codes: -> { TicketCode.forget_old },
    webhooks_failed: -> { WebhookEvent.forget_failed_content },
    # A refund goes after its payment, and a reimbursement after what it paid.
    payments: -> { Payment.forget_old },
    refunds: -> { Refund.forget_old },
    expenses: -> { Expense.forget_old },
    reimbursements: -> { Reimbursement.forget_old },
    # After everything that tells whether somebody still has something to do with the Casal.
    contacts_that_asked: -> { Contact.let_go_of_those_who_asked },
    contacts_inactive: -> { ContactCleanup.run },
    # What a deletion left behind when its job was lost.
    files_left_behind: -> { ActiveStorage::Blob.unattached.where(created_at: ..1.day.ago).find_each.count { it.purge || true } }
  }
end
