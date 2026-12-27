if Rails.env.local?
  Part.list.each(&:switch_on)
  Identity.create!(email_address: "anna@example.com", test_data: true).then { Member.create! identity: it, name: "Anna Prova", test_data: true } if Member.none?
end
