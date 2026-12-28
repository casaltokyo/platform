class Gestio::ActivitiesController < Gestio::RecordsController
  private

  def model = Activity

  # The next ones first. Those of the past are on a page of their own.
  def show_list(**)
    @past = params[:quan] == "passades"
    activities = @past ? Activity.dated.past : Activity.dated.upcoming
    @records = one_page(for_list(activities), total: activities.count)
    @record ||= Activity.new(series_id: params[:serie])
    render("gestio/activities/index", **)
  end

  def first_fields = params.expect(record: %i[kind_name starts_at ends_at series_id])

  def fields
    %i[ends_at fewest kind_name most_adults most_infants most_minors needs_sign_up pay_until places poster_id refund_until responsible_id second_responsible_id series_id
      sign_up_closes_at sign_up_opens_at starts_at term_id venue_id] +
      [asks: [], bands_without_place: [], pay_later: [], rates_attributes: [%i[id category name_ca name_ja price stock]]]
  end
end
