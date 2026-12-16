require "minitest/autorun"
require "fileutils"
require "tmpdir"
require "yaml"
require "sumi"

module Sumi
  module Fixture
    def self.site
      root = Pathname(Dir.mktmpdir("sumi"))
      yield Builder.new(root)
      root
    end

    class Builder
      def initialize(root)
        @root = root
      end

      def file(path, contents)
        destination = @root.join(path)
        FileUtils.mkdir_p(destination.dirname)
        File.write(destination, contents)
        destination
      end

      def page(path, body, fields = {})
        title = fields.fetch(:title) { path.split("/").last.tr("-", " ").sub(/\A./, &:upcase) }
        data = { "title" => title }
        fields.each { |key, value| data[key.to_s] = value unless key.to_s == "title" }
        yaml = YAML.dump(data).delete_prefix("---\n")
        file("content/#{path}.md", "---\n#{yaml}---\n\n#{body}\n")
      end

      def blueprint(name, contents)
        file("site/blueprints/#{name}.yml", contents)
      end

      def template(name, inner)
        file("site/templates/#{name}.html.erb", <<~HTML)
          <!doctype html>
          <html lang="en">
            <head>
              <meta charset="utf-8">
              <title><%= page.title %></title>
            </head>
            <body class="template-#{name}">
              <h1><%= page.title %></h1>
              #{inner}
            </body>
          </html>
        HTML
      end
    end
  end
end
