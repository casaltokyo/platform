# Dinners of the series that has a manual in the fixtures.
module SamplePlans
  private

  def dinner_on(starts_at, series: series(:winter_dinner), title: "Sopar d'hivern", **)
    starts_at = starts_at.in_time_zone
    Activity.create!(kind_name: "free", starts_at:, ends_at: starts_at + 3.hours, series:, **).tap do |activity|
      activity.save_draft("ca", seen: nil, by: nil, title:, blocks: [])
      activity.current_editions.reset
      activity.give_address
    end
  end

  def days_of(tasks) = tasks.to_h { [it.name, it.due_on.iso8601] }
end
