# Makes one contact of two that are the same person. What the kept one says stays, and the other fills in
# what it lacks. Everything that belongs to the other moves, also what a later part adds with has_many.
class Contact::Merge
  FILLED_IN = %w[language name phone]

  def initialize(kept, other)
    raise ArgumentError, "A contact is not joined with itself" if kept == other

    @kept = kept
    @other = other
  end

  def call
    Contact.transaction do
      [@kept, @other].sort_by(&:id).each(&:lock!)
      join_families
      # The address that was confirmed last is where the newsletter goes.
      confirmed = [@kept, @other].select { it.subjects.any? }.max_by { it.subscriptions.current.maximum(:created_at) }&.identity_id
      move_what_belongs_to_it
      left = {identity: @other.identity, **@other.slice(*FILLED_IN)}.reject { |name, _| @kept.public_send(name).present? }
      # Two contacts never have the same main address, not even for a moment.
      @other.update_columns identity_id: nil
      @kept.update! roles: @kept.roles | @other.roles, **left, **{identity_id: confirmed}.compact
      @other.reload.destroy!
      @kept.keep_last_word
    end
    @kept
  end

  private

  def join_families
    return if @other.family.nil? || @other.family == @kept.family

    @kept.family ? @kept.family.take_in(@other.family) : @kept.update!(family: @other.family)
    @other.reload
  end

  def move_what_belongs_to_it
    Contact.reflect_on_all_associations(:has_many).reject(&:through_reflection?).each do |association|
      @other.public_send(association.name).to_a.each { it.update! association.foreign_key => @kept.id }
    end
    [@kept, @other].each(&:reload)
  end
end
