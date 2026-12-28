# The families of the Casal Patufet, from the answers to their census, the newest at the end. The answers of one address
# are one family. What each one says fills in what is missing, and a no to the photos stays a no.
#
# An answer can also name the address of another adult. Whoever has it would see the children, and anybody can write
# any address in a form, so it gives nothing: the output says in which lines there is one, and a member adds that adult.
class Wix::Private::Families < Wix::Private::Step
  COLUMNS = %w[when email parent photos child_1 birth_date_1]
  MOST_CHILDREN = 3

  Answer = Data.define(:number, :id, :address, :other_address, :name, :phone, :language, :photos_allowed, :children)
  Kid = Data.define(:name, :birth_date, :allergies) do
    def same?(child) = Contact.fold(name) == Contact.fold(child.name) && (birth_date.nil? || child.birth_date.nil? || birth_date == child.birth_date)

    # A name is not always written the same way. Too many without photos is better than one too few.
    def could_be?(child) = same?(child) || (birth_date.present? && birth_date == child.birth_date)
  end

  def bring(rows, people:)
    @people = people
    answers = rows.map { read it }
    twice = answers.map(&:id).tally.count { |_, times| times > 1 }
    raise Stopped, "The census has #{twice} times that are there more than once" if twice > 0

    @counts[:census_answers] = answers.size
    fresh = answers.reject { row(:census, it.id) }
    each_numbered(answers.group_by(&:address).values, "Family") { |family| bring_family family }
    agree_about_photos answers, fresh
    say_who_is_missing answers
  end

  private

  def read(row)
    children = (1..MOST_CHILDREN).filter_map { |n| Kid.new(name: row["child_#{n}"].squish, birth_date: row.date("birth_date_#{n}"), allergies: row["allergies_#{n}"]) if row["child_#{n}"] }
    address, other_address = %w[email email_2].map { |column| row[column] && (email_in(row[column]) || row.stop(column)) }
    Answer.new(number: row.number, id: row["when"] || row.stop("when"), address: address || row.stop("email"), other_address:, name: row["parent"]&.squish,
      phone: phone_in(row), language: language_in(row), photos_allowed: row.answer("photos"), children:)
  end

  def phone_in(row)
    phone = Contact.normalize_value_for(:phone, row["phone"].to_s)
    phone if phone.nil? || phone.match?(Contact::PHONE) || row.stop("phone")
  end

  def language_in(row)
    case row["language"]
    when nil then nil
    when /\A(ca\b|catal)/i then "ca"
    when /\A(ja\b|jap|日本)/i then "ja"
    else row.stop "language"
    end
  end

  # Two adults who answer about one child have a family each. Without a yes of one of them the child is in no photo.
  def agree_about_photos(answers, fresh)
    answers.reject(&:photos_allowed).each do |without|
      linked = answers.select { it != without && [without, it].intersect?(fresh) && [it.address, it.other_address].compact.intersect?([without.address, without.other_address]) }
      linked.filter_map { row(:census, it.id)&.record }.uniq.flat_map { decisions(it.children).to_a }.each do |child|
        child.update! photos_allowed: without.photos_allowed if child.photos_allowed && without.children.any? { it.could_be? child }
      end
    end
  end

  def say_who_is_missing(answers)
    lines = answers.select { |answer| answer.other_address && (family = row(:census, answer.id)&.record) && family.contacts.none? { |adult| adult.identities.any? { it.email_address == answer.other_address } } }
    @counts[:census_lines_with_another_adult] = lines.map(&:number).join(", ") if lines.any?
  end

  def bring_family(answers)
    known = answers.filter_map { row(:census, it.id) }
    if known.any?(&:deleted?) || (known.empty? && @people.gone?(addresses: [answers.first.address]))
      @counts[:families_deleted_here] += 1
      return
    end
    fresh = answers.reject { row(:census, it.id) }
    return @counts[:families_same] += 1 if fresh.empty?

    family = known.first&.record || family_of(answers.last)
    fresh.each do |answer|
      answer.children.each { bring_child it, answer, family }
      keep :census, answer.id, family
    end
    @counts[known.any? ? :families_with_new_answers : :families_new] += 1
  end

  def family_of(newest)
    parent = real(Contact.for(newest.address, test_data: @test_data))
    parent.update! family: parent.family || Family.new(test_data: @test_data), **newest.to_h.slice(:name, :phone, :language).reject { |field, _| parent[field] }
    parent.family
  end

  def bring_child(kid, answer, family)
    withdraw_yes kid, family, answer.photos_allowed unless answer.photos_allowed
    child = decisions(family.children).to_a.find { kid.same? it }
    unless child
      family.children.create! name: kid.name, birth_date: kid.birth_date, allergies: kid.allergies, photos_allowed: answer.photos_allowed, test_data: @test_data
      return @counts[:children_new] += 1
    end

    child.photos_allowed = false if answer.photos_allowed == false
    child.update! birth_date: child.birth_date || kid.birth_date, allergies: [child.allergies, kid.allergies].compact.uniq.join("\n").presence
  end

  # A later answer without a yes takes the yes away, and one with a yes gives nothing back.
  def withdraw_yes(kid, family, answer)
    decisions(family.children).to_a.select { it.photos_allowed && kid.could_be?(it) }.each { it.update! photos_allowed: answer }
  end
end
