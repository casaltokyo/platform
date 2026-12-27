module ContactsHelper
  def language_in_words(language) = (language_name(language) if language)
  def photos_allowed_in_words(answer) = t({true => "allowed", false => "refused", nil => "no_answer"}.fetch(answer), scope: "gestio.families.children.form")
  def roles_in_words(roles) = roles.map { t(it, scope: "gestio.contacts.roles") }.to_sentence
end
