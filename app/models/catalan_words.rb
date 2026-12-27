# The words of a Catalan text, to find a term also in the plural and behind an article: "l'associació" is
# in "les associacions", and the other way round.
class CatalanWords
  # Before -es the spelling of some consonants changes.
  BEFORE_ES = {"qu" => "qü", "gu" => "gü", "c" => "qu", "g" => "gu", "j" => "g", "ç" => "c"}
  WITHOUT_ACCENT = {"à" => "a", "è" => "e", "é" => "e", "í" => "i", "ï" => "i", "ò" => "o", "ó" => "o", "ú" => "u"}

  ARTICLES = %w[el els l la les]

  def self.split(text) = text.downcase.scan(/[\p{L}\p{M}\p{N}·]+/)

  # The forms that a word may have in the plural. One that does not exist does no harm.
  def self.plurals(word)
    case word
    when /\A[^aeiou]{1,2}[aeiou]\z/ then ["#{word}ns", "#{word}s"]
    when /\A(.*?)(qu|gu|[cgjç])?a\z/ then ["#{$1}#{BEFORE_ES[$2]}es"]
    when /\A(.+)([àèéíïòóú])\z/ then ["#{$1}#{WITHOUT_ACCENT[$2]}ns", "#{$1}ïns", "#{word}s"]
    when /\A(.*)([àèéíïòóú])s\z/ then ["#{$1}#{WITHOUT_ACCENT[$2]}sos", "#{$1}#{WITHOUT_ACCENT[$2]}ssos", "#{$1}ïsos"]
    when /\A(.+)ig\z/ then ["#{word}s", "#{$1}jos", "#{$1}tjos", "#{$1}itjos"]
    when /[sçxz]\z/ then ["#{word}os", "#{word}sos"]
    when /(sc|st|xt)\z/ then ["#{word}s", "#{word}os"]
    else ["#{word}s"]
    end
  end

  def initialize(text)
    @words = self.class.split(text)
    @forms = @words.uniq.index_with { [it, *self.class.plurals(it)].to_set }
  end

  def include?(term)
    words = self.class.split(term)
    words.shift if words.many? && words.first.in?(ARTICLES)
    wanted = words.map { [it, [it, *self.class.plurals(it)]] }
    return false if wanted.empty?

    @words.each_cons(wanted.size).any? do |words|
      words.zip(wanted).all? { |word, (single, forms)| forms.include?(word) || @forms[word].include?(single) }
    end
  end
end
