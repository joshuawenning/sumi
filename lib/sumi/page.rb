require_relative "markdown"

module Sumi
  Media = Struct.new(:name, :url, :path, keyword_init: true)

  class Page
    attr_reader :slug, :url, :template, :children, :drafts, :files, :parent, :body, :fields, :directory, :content_path, :sort_number

    def initialize(fields:, body:, slug:, url:, template:, parent:, sort_number:, sort_name:, directory:, content_path:, draft: false)
      @fields = fields
      @body = body
      @slug = slug
      @url = url
      @template = template
      @parent = parent
      @sort_number = sort_number
      @sort_name = sort_name
      @directory = directory
      @content_path = content_path
      @draft = draft
      @children = []
      @drafts = []
      @files = []
    end

    def draft?
      @draft
    end

    def title
      value = @fields["title"]
      return value if value.is_a?(String) && !value.strip.empty?

      slug.tr("-", " ").sub(/\A./, &:upcase)
    end

    def text
      @text ||= Markdown.to_html(body)
    end

    def add_child(page)
      @children << page
    end

    def add_draft(page)
      @drafts << page
    end

    def add_file(file)
      @files << file
    end

    def sort_key
      [@sort_number.nil? ? 1 : 0, @sort_number || 0, @sort_name]
    end

    def [](name)
      @fields[name.to_s]
    end

    def method_missing(name, *args, &block)
      key = name.to_s
      if args.empty? && block.nil? && @fields.key?(key)
        @fields[key]
      else
        super
      end
    end

    def respond_to_missing?(name, include_private = false)
      @fields.key?(name.to_s) || super
    end

    def freeze_tree
      @children.sort_by!(&:sort_key)
      @children.freeze
      @drafts.sort_by!(&:sort_key)
      @drafts.freeze
      @files.freeze
      @children.each(&:freeze_tree)
      @drafts.each(&:freeze_tree)
      self
    end
  end
end
