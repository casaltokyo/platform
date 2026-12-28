# A page about one year of the grant: the one of the address, or else the one of today, or the newest.
module OfGrantYear
  extend ActiveSupport::Concern

  included { before_action :find_grant_year }

  private

  # Nil while the board has created none.
  def find_grant_year
    @grant_years = GrantYear.newest_first.to_a
    @grant_year = params[:any] ? year_of_address : @grant_years.find { Date.current.between?(it.starts_on, it.ends_on) } || @grant_years.first
  end

  def year_of_address = @grant_years.find { it.starts_on.year.to_s == params[:any] } || not_found
end
