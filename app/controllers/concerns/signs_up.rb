# For the steps of the form to sign up. An address from before the activity was renamed leads there too: a form can
# be open for hours.
module SignsUp
  extend ActiveSupport::Concern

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
    family = Current.identity&.contact&.family if @activity.for_families?
    family ? family.children.where(id: sent_children).oldest_first : []
  end

  def sent_children = Array(params[:children]).uniq

  # How many of each age and of each product: places[adult]=2.
  def numbers = %i[places products].to_h { [it, params[it].respond_to?(:to_unsafe_h) ? params[it].to_unsafe_h : {}] }
end
