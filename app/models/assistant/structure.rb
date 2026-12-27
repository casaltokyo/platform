# The shape of an answer, from its fields in JSON Schema. Every field is required and no other is
# allowed: one that may have no value says type: %w[string null].
class Assistant::Structure
  attr_reader :schema

  def initialize(fields)
    @schema = close(type: "object", properties: fields)
  end

  # The companies differ in how strictly they hold a model to the structure.
  def fits?(value, schema = @schema)
    return false unless Array(schema[:type]).any? { type? it, value }
    return false if schema[:enum]&.exclude?(value)

    case value
    when Hash then value.keys.sort == schema[:properties].keys.sort && value.all? { |name, inner| fits? inner, schema[:properties][name] }
    when Array then value.all? { fits? it, schema[:items] }
    else true
    end
  end

  private

  def close(schema)
    case schema
    in {properties: Hash => fields} then {**schema, properties: fields.transform_values { close it }, required: fields.keys.map(&:to_s), additionalProperties: false}
    in {items: Hash => items} then {**schema, items: close(items)}
    else schema
    end
  end

  def type?(name, value)
    case name
    when "array" then value.is_a? Array
    when "boolean" then value.in? [true, false]
    when "integer" then value.is_a? Integer
    when "null" then value.nil?
    when "number" then value.is_a? Numeric
    when "object" then value.is_a? Hash
    when "string" then value.is_a? String
    end
  end
end
