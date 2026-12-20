require "yaml"
require_relative "error"

module Sumi
  # The fields a content file holds: YAML front matter, then an optional Markdown body.
  # A blueprint is named like the template (`note.yml` for `note.html.erb` and `note.md`).
  class Blueprint
    Field = Struct.new(:name, :type, keyword_init: true)
    Body = Struct.new(:type, keyword_init: true)

    FIELD_TYPES = %w[image text].freeze
    BODY_TYPES = %w[markdown].freeze

    attr_reader :name, :fields, :body

    def self.read(path)
      bytes = File.binread(path)
      text = bytes.dup.force_encoding("UTF-8")
      unless text.valid_encoding?
        raise ContentError, "#{path} is not valid UTF-8"
      end
      text.delete_prefix!("\uFEFF")
      parse(text, path, name: File.basename(path.to_s, ".yml"))
    end

    def self.parse(source, path = "blueprint", name: nil)
      data = load_yaml(source, path)
      unless data.is_a?(Hash)
        raise ContentError, "#{path} must be a mapping"
      end

      unknown = data.keys.map(&:to_s) - %w[fields body]
      unless unknown.empty?
        raise ContentError, "#{path} has unknown #{unknown.join(", ")}"
      end
      unless data.key?("fields")
        raise ContentError, "#{path} must list fields"
      end

      new(
        name: name,
        fields: parse_fields(data["fields"], path),
        body: data.key?("body") ? parse_body(data["body"], path) : nil
      )
    end

    def self.load_yaml(source, path)
      YAML.safe_load(source, aliases: false)
    rescue Psych::Exception => error
      raise ContentError, "#{path} has invalid YAML (#{error.message})"
    end
    private_class_method :load_yaml

    def self.parse_fields(raw, path)
      unless raw.is_a?(Hash)
        raise ContentError, "#{path} fields must be a mapping"
      end

      raw.map { |name, definition| parse_field(name, definition, path) }.freeze
    end
    private_class_method :parse_fields

    def self.parse_field(name, definition, path)
      unless name.is_a?(String) && !name.empty?
        raise ContentError, "#{path} has an invalid field name"
      end
      unless definition.is_a?(Hash)
        raise ContentError, "#{path} field #{name} must be a mapping"
      end

      unknown = definition.keys.map(&:to_s) - %w[type]
      unless unknown.empty?
        raise ContentError, "#{path} field #{name} has unknown #{unknown.join(", ")}"
      end

      type = definition["type"]
      unless type.is_a?(String) && FIELD_TYPES.include?(type)
        raise ContentError, "#{path} field #{name} has an unknown type"
      end

      Field.new(name: name, type: type)
    end
    private_class_method :parse_field

    def self.parse_body(raw, path)
      unless raw.is_a?(Hash)
        raise ContentError, "#{path} body must be a mapping"
      end

      unknown = raw.keys.map(&:to_s) - %w[type]
      unless unknown.empty?
        raise ContentError, "#{path} body has unknown #{unknown.join(", ")}"
      end

      type = raw["type"]
      unless type.is_a?(String) && BODY_TYPES.include?(type)
        raise ContentError, "#{path} body has an unknown type"
      end

      Body.new(type: type)
    end
    private_class_method :parse_body

    def initialize(name:, fields:, body:)
      @name = name
      @fields = fields
      @body = body
      @by_name = fields.to_h { |field| [field.name, field] }
    end

    def field(name)
      @by_name[name.to_s]
    end
  end
end
