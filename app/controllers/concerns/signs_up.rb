# For the steps of the form to sign up. An address from before the activity was renamed leads there too: a form can
# be open for hours.
module SignsUp
  extend ActiveSupport::Concern
  include TakesNumbers

  included do
    before_action :find_activity
  end

  private

  def find_activity
    found = Address.find_by(path: "#{Activity.folder}/#{params[:slug]}")&.owner
    @activity = found if found.is_a?(Activity) && Activity.on_site? && found.visible?
    not_found unless @activity
  end

  # The children of the family that is signed in, of those that were ticked. What is sent proves nothing.
  def ticked_children
    contact = Current.identity&.contact if @activity.for_families?
    contact ? contact.children.where(id: sent_children).oldest_first : []
  end

  def sent_children = Array(params[:children]).grep(String).uniq
end
