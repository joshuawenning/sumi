require "kramdown"
require "kramdown-parser-gfm"

module Sumi
  # Renders a Markdown body to HTML. Raw HTML in the source is escaped, so a
  # template can print the result without escaping it again.
  module Markdown
    module_function

    def to_html(source)
      document = Kramdown::Document.new(
        source.to_s,
        input: "GFM",
        syntax_highlighter: nil
      )
      SafeHtml.convert(document.root, document.options).first
    end

    class SafeHtml < Kramdown::Converter::Html
      def convert_html_element(element, indent)
        inner = element.children.map { |child| convert(child, indent) }.join
        opening = "<#{element.value}#{html_attributes(element.attr)}>"
        closing = "</#{element.value}>"
        escape_html(opening) + inner + escape_html(closing)
      end

      def convert_raw(element, _indent)
        escape_html(element.value.to_s)
      end

      def convert_xml_comment(element, _indent)
        escape_html(element.value.to_s)
      end
      alias convert_xml_pi convert_xml_comment

      def convert_a(element, indent)
        return super if safe_url?(element.attr["href"])

        inner(element, indent)
      end

      def convert_img(element, _indent)
        return super if safe_url?(element.attr["src"])

        escape_html(element.attr["alt"].to_s)
      end

      def safe_url?(url)
        url = url.to_s.strip
        return true if url.empty?
        return false if url.start_with?("//", "\\")
        return false if url.match?(/[[:cntrl:]]/)

        if (scheme = url[/\A([A-Za-z][A-Za-z0-9+.-]*):/, 1])
          return %w[http https mailto].include?(scheme.downcase)
        end

        true
      end
    end
  end
end
