# The children that a family saves once, to pick them each time that it signs up. Whoever comes from a sign-up goes back
# there with the child ticked.
class Open::ChildrenController < Open::BaseController
  signed_in_only
  rate_limit to: 30, within: 1.hour, only: %i[create update], by: -> { Current.identity.id }, with: -> { redirect_to family_path, status: :see_other, alert: t("open.too_many_tries") }

  before_action :find_child, only: %i[edit update]
  before_action -> { redirect_to family_path, status: :see_other, alert: t("open.children.closed") unless Consent.published?(:data_abroad) }
  helper_method :questions, :sign_up

  def new
    @child = Child.new
  end

  def create
    @child = Child.new(family: Current.identity.contact&.family || Family.new, **child_params)
    return go_back if @child.valid?(:family) && save_new_child

    render :new, status: :unprocessable_content
  end

  def edit
  end

  def update
    return go_back if save_changes

    render :edit, status: :unprocessable_content
  end

  private

  def find_child
    @child = Current.identity.contact&.children&.find_by(id: params[:id]) or not_found
  end

  def child_params = params.expect(child: %i[allergies birth_date name photos_allowed])

  def questions = @_questions ||= Consent.missing(:data_abroad, contact: Current.identity.contact)

  # The board can have written the child, and then nobody has accepted the policy yet.
  def save_changes
    asked = questions
    accepted = true
    Child.transaction do
      saved = @child.save_from_family(child_params, read: params[:settings_read])
      accepted = asked.none? || Consent.give(Current.identity.contact, asked, answer: params[:consent], form: "family") if saved
      raise ActiveRecord::Rollback unless saved && accepted

      true
    end.tap { @child.errors.add :base, :not_accepted unless accepted }
  end

  # The other parent can have saved the same child since the form was checked, so it is checked again with the children
  # that the family has now.
  def save_new_child
    asked = questions
    accepted = false
    Child.transaction do
      contact = Current.identity.contact || Contact.of_visitor(Current.identity.email_address, language: I18n.locale, test_data: Current.identity.test_data)
      accepted = Consent.give(contact, asked, answer: params[:consent], form: "family")
      raise ActiveRecord::Rollback unless accepted

      family = contact.join_or_begin_family(test_data: contact.trying?).reload
      @child.assign_attributes family:, test_data: family.test_data || Part.trying?
      @child.save(context: :family) || raise(ActiveRecord::Rollback)
    end.tap { @child.errors.add :base, :not_accepted unless accepted }
  end

  # The session that is being signed up for, and the children that were ticked there.
  def sign_up
    {activity: params[:activity], children: Array(params[:children])}.compact_blank if params[:activity].present?
  end

  def go_back
    return redirect_to(family_path, status: :see_other, notice: t("open.children.saved")) unless sign_up

    redirect_to places_path(slug: sign_up[:activity], children: sign_up.fetch(:children, []) | [@child.id]), status: :see_other, notice: t("open.children.saved")
  end
end
