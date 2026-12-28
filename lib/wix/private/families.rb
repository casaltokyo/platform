# The families of the Casal Patufet, from the answers to their census. Several answers with one address are one family,
# and the newest one counts, except that a no to the photos stays a no.
class Wix::Private::Families < Wix::Private::Step
  COLUMNS = %w[when email parent photos child_1 birth_date_1]
  MOST_CHILDREN = 3

  Answer = Data.define(:number, :id, :addresses, :name, :phone, :language, :photos_allowed, :children)
  Kid = Data.define(:name, :birth_date, :allergies)

  def bring(rows, people:)
    @people = people
    answers = rows.map { read it }
    twice = answers.map(&:id).tally.count { |_, times| times > 1 }
    raise Stopped, "The census has #{twice} times that are there more than once" if twice > 0

    @counts[:census_answers] = answers.size
    each_numbered(together(answers), "Family") { |family| bring_family family }
  end

  private

  def read(row)
    children = (1..MOST_CHILDREN).filter_map { |n| Kid.new(name: row["child_#{n}"].squish, birth_date: row.date("birth_date_#{n}"), allergies: row["allergies_#{n}"]) if row["child_#{n}"] }
    addresses = %w[email email_2].filter_map { |column| row[column] && (email_in(row[column]) || row.stop(column)) }
    Answer.new(number: row.number, id: row["when"] || row.stop("when"), addresses: addresses.uniq.presence || row.stop("email"), name: row["parent"]&.squish,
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

  def together(answers)
    answers.each_with_object([]) do |answer, families|
      same, others = families.partition { |family| family.any? { it.addresses.intersect? answer.addresses } }
      families.replace [*others, [*same.flatten, answer].sort_by(&:number)]
    end
  end

  def bring_family(answers)
    known = answers.filter_map { row(:census, it.id) }
    addresses = answers.flat_map(&:addresses).uniq
    if known.any?(&:deleted?) || (known.empty? && @people.gone?(addresses:))
      @counts[:families_deleted_here] += 1
      return
    end
    fresh = answers.reject { row(:census, it.id) }
    return @counts[:families_same] += 1 if fresh.empty?

    family = known.first&.record || family_of(answers.last, addresses)
    fresh.each do |answer|
      answer.children.each { bring_child it, answer, family }
      keep :census, answer.id, family
    end
    @counts[known.any? ? :families_with_new_answers : :families_new] += 1
  end

  def family_of(newest, addresses)
    parents = addresses.filter_map { @people.known_by [it] }.uniq
    parents = [Contact.create!(email_address: addresses.first, name: newest.name, phone: newest.phone, language: newest.language, test_data: @test_data)] if parents.empty?
    family = parents.filter_map(&:family).first || Family.create!(test_data: @test_data)
    # An address with nobody behind is another one of the first parent.
    addresses.each { parents.first.add_address it unless @people.known_by([it]) }
    parents.each { it.update! family: it.family || family, phone: it.phone || newest.phone, language: it.language || newest.language, name: it.name || newest.name }
    family
  end

  def bring_child(kid, answer, family)
    child = family.children.to_a.find { Contact.fold(it.name) == Contact.fold(kid.name) && (it.birth_date.nil? || kid.birth_date.nil? || it.birth_date == kid.birth_date) }
    unless child
      family.children.create! name: kid.name, birth_date: kid.birth_date, allergies: kid.allergies, photos_allowed: answer.photos_allowed, test_data: @test_data
      return @counts[:children_new] += 1
    end

    # A later answer without a yes takes the yes away, and one with a yes gives nothing back.
    child.photos_allowed = answer.photos_allowed unless answer.photos_allowed || child.photos_allowed == false
    child.update! birth_date: child.birth_date || kid.birth_date, allergies: [child.allergies, kid.allergies].compact.uniq.join("\n").presence
  end
end
