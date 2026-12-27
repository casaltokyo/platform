# A public list with a number of records on each page. Included after AtAddress.
module InPages
  IN_A_LIST = 12

  private

  def one_page(records)
    total = records.count
    @page = request.path_parameters.fetch(:page, 1).to_i
    @pages = [total.ceildiv(IN_A_LIST), 1].max
    not_found if @page > @pages

    records.for_list.limit(IN_A_LIST).offset((@page - 1) * IN_A_LIST)
  end

  # The lists of the two languages do not have the same records, nor the same number of pages.
  def languages_here = (@page.to_i > 1) ? [I18n.locale] : super
end
