require "herb"
require "herb/engine"
require_relative "error"

module Sumi
  class Renderer
    def initialize(templates)
      @templates = Pathname(templates)
    end

    def render(page:, site:)
      path = template_path(page.template)
      source = File.read(path, encoding: "UTF-8")
      compiled = Herb::Engine.new(source, filename: path.to_s, escape: true).src
      View.new(page, site).render(compiled, path.to_s)
    end

    def template_path(name)
      specific = @templates.join("#{name}.html.erb")
      return specific if specific.file?

      fallback = @templates.join("default.html.erb")
      return fallback if fallback.file?

      raise TemplateError, "No #{name}.html.erb template and no default.html.erb in #{@templates}"
    end
  end

  class View
    def initialize(page, site)
      @page = page
      @site = site
    end

    attr_reader :page, :site

    def render(compiled, filename)
      instance_eval(compiled, filename, 1)
    end
  end
end
