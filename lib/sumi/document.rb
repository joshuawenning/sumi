require "yaml"
require "date"
require_relative "error"

module Sumi
  # A content file: YAML front matter, then a Markdown body.
  class Document
    FRONT_MATTER = /\A---[ \t]*\r?\n(.*?)(?:\r?\n)?---[ \t]*(?:\r?\n|\z)(.*)\z/m

    attr_reader :fields, :body

    def self.read(path)
      bytes = File.binread(path)
      text = bytes.dup.force_encoding("UTF-8")
      unless text.valid_encoding?
        raise ContentError, "#{path} is not valid UTF-8"
      end
      text.delete_prefix!("\uFEFF")
      parse(text, path)
    end

    def self.parse(source, path = "content file")
      match = source.match(FRONT_MATTER)
      unless match
        raise ContentError, "#{path} must start with YAML front matter"
      end

      raw_fields = match[1].to_s
      fields = raw_fields.strip.empty? ? {} : load_fields(raw_fields, path)
      unless fields.is_a?(Hash)
        raise ContentError, "#{path} front matter must be a mapping"
      end

      new(fields.transform_keys(&:to_s), match[2].to_s.lstrip)
    end

    def self.load_fields(raw_fields, path)
      YAML.safe_load(raw_fields, permitted_classes: [Date, Time], aliases: false)
    rescue Psych::Exception => error
      raise ContentError, "#{path} has invalid front matter (#{error.message})"
    end
    private_class_method :load_fields

    def initialize(fields, body)
      @fields = fields
      @body = body
    end
  end
end
