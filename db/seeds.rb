FirstContent.create
LegalText.write_missing
NewsletterIssue.write_welcome

if Rails.env.local?
  Part.list.each(&:switch_on)
  Identity.create!(email_address: "anna@example.com", test_data: true).then { Member.create! identity: it, name: "Anna Prova", test_data: true } if Member.none?
  if GlossaryEntry.none?
    {"casal" => ["カザル", "El nom de l'associació. No es tradueix."], "castell" => ["人間の塔", "Els castells humans, no l'edifici."],
     "castanyada" => ["カスタニャーダ", nil], "junta" => ["理事会", nil]}
      .each { |catalan, (japanese, note)| GlossaryEntry.create! catalan:, japanese:, note:, test_data: true }
  end
  require_relative "seeds/invented_content"
  InventedContent.create if Post.none?
end
