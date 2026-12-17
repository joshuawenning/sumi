require "herb"
require "herb/engine"
require_relative "error"

module Sumi
  class Renderer
    def self.compile(path)
      source = File.read(path, encoding: "UTF-8")
      compiled = Herb::Engine.new(source, filename: path.to_s, escape: true).src
      mod = Module.new
      mod.module_eval("def render_template\n#{compiled}\nend", path.to_s, 1)
      mod
    end
  end

  class View
    def initialize(page, site)
      @page = page
      @site = site
    end

    attr_reader :page, :site
  end
end
