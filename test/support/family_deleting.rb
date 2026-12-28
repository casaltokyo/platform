# Sends the form with which a family deletes itself, as the page that is open gives it.
module FamilyDeleting
  private

  def open_deletion
    get family_deletion_path
    @page_token = css_select("input[name=page_token]").first&.[]("value")
  end

  def send_deletion(**) = post(family_deletion_path, params: {page_token: @page_token, **})
end
