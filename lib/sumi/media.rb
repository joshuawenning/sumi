require_relative "measure"

module Sumi
  # A file beside a page. Images know their size, and a template can ask for that size.
  class Media
    IMAGE_EXTENSIONS = %w[.avif .gif .jpeg .jpg .png .svg .webp].freeze

    attr_reader :name, :url, :path

    def initialize(name:, url:, path:, alt: nil)
      @name = name
      @url = url
      @path = path
      @alt = alt
    end

    def image?
      IMAGE_EXTENSIONS.include?(File.extname(name).downcase)
    end

    def alt
      text = @alt.to_s.strip
      return text unless text.empty?

      name.sub(/\.[^.]+\z/, "").tr("-_", " ").sub(/\A./, &:upcase)
    end

    def width
      size&.first
    end

    def height
      size&.last
    end

    private

    def size
      return @size if defined?(@size)

      @size = image? ? Measure.size(path) : nil
    end
  end
end
