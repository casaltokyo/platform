# That the contacts nobody has heard of for years were deleted, which happens once a year, and how many they were.
class ContactCleanup < ApplicationRecord
  EVERY = 1.year
  HEARD_WITHIN = 3.years

  class << self
    def run
      return 0 unless due?

      transaction { create!(deleted: Contact.inactive_since(HEARD_WITHIN.ago).count(&:destroy)) }.deleted
    end

    private

    # The first time when the site has been open to everybody for a year.
    def due?
      last = maximum(:created_at) || opened_at
      !last.nil? && last <= EVERY.ago
    end

    def opened_at
      times = Part::OPEN_THE_SITE.map { Part[it].switched_on_at }
      times.max if times.all?
    end
  end
end
