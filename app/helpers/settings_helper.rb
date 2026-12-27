module SettingsHelper
  # The label of the form, so that a member finds the field.
  def setting_label(record, name)
    return t("gestio.texts.settings.path") if name == :path

    name = name.to_s.delete_suffix("_id")
    t name, scope: "gestio.#{record.model_name.plural}.fields", default: record.class.human_attribute_name(name)
  end

  # What a setting says now. One that a member would not understand as it is stored has a helper of its
  # own, such as kind_name_in_words.
  def setting_in_words(record, name)
    name = name.to_s.delete_suffix("_id")
    value = record.public_send(name)
    words = respond_to?(:"#{name}_in_words") ? public_send(:"#{name}_in_words", value) : value_in_words(value)
    words.presence || t("gestio.settings.nothing")
  end

  private

  def value_in_words(value)
    case value
    when true, false then t(value.to_s, scope: "gestio.settings")
    when BigDecimal then value.to_s("F")
    when Date, Time then l(value, format: :long)
    when ApplicationRecord then value.name
    else value.to_s
    end
  end
end
