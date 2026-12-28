# Makes one contact of two that are the same person. What the kept one says stays, and the other fills in
# what it lacks. Everything that belongs to the other moves, also what a later part adds with has_many.
class Contact::Merge
  FILLED_IN = %w[family_messages_stopped_at language name phone]

  def initialize(kept, other)
    raise ArgumentError, "A contact is not joined with itself" if kept == other

    @kept = kept
    @other = other
  end

  def call
    Contact.transaction do
      [@kept, @other].sort_by(&:id).each(&:lock!)
      join_families
      reader = @other.identity_id if @other.subjects.any? && @kept.subjects.none?
      join_reimbursements
      addresses = [@kept, @other].flat_map { |contact| contact.subscriptions.current.map { [it.id, contact.email_address] } }.to_h
      move_what_belongs_to_it
      left = {identity: @other.identity, **@other.slice(*FILLED_IN)}.reject { |name, _| @kept.public_send(name).present? }
      # Two contacts never have the same main address, not even for a moment.
      @other.update_columns identity_id: nil
      @kept.update! roles: @kept.roles | @other.roles, **left
      @other.reload.destroy!
      @kept.keep_last_word addresses
      # The main address of somebody who receives nothing can be one that no longer exists.
      @kept.update! identity_id: reader if reader && @kept.subjects.any?
      # The kept one can have left a subject that the other one brings.
      @kept.allow_at_postmark
      @kept.keep_for_good unless @kept.test_data && @other.test_data
    end
    @kept
  end

  private

  def join_families
    return if @other.family.nil? || @other.family == @kept.family

    @kept.family ? @kept.family.take_in(@other.family) : @kept.update!(family: @other.family)
    @other.reload
  end

  # Nobody has two that are pending.
  def join_reimbursements
    @kept.pending_reimbursement.take_in @other.pending_reimbursement if @kept.pending_reimbursement && @other.pending_reimbursement
  end

  def move_what_belongs_to_it
    Contact.reflect_on_all_associations(:has_many).reject(&:through_reflection?).each do |association|
      # Another owner is no change of the record itself: a list of what changed since a moment goes by updated_at.
      @other.public_send(association.name).to_a.each do |record|
        record.assign_attributes association.foreign_key => @kept.id
        record.save! touch: false
      end
    end
    [@kept, @other].each(&:reload)
  end
end
