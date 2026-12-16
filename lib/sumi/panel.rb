require "erb"
require "herb"
require "herb/engine"
require "pathname"
require "rack"
require "uri"
require_relative "document"
require_relative "site"

module Sumi
  # Editorial panel. It reads and writes the site's content files; it does not keep a second store.
  class Panel
    def initialize(root:, path:)
      @root = Pathname(root)
      @path = path
    end

    def call(env)
      @request = Rack::Request.new(env)
      method = @request.request_method

      return asset if @path == "/panel/assets/panel.css"
      return text(405, "Method not allowed", "allow" => "GET, HEAD, POST") unless %w[GET HEAD POST].include?(method)
      return text(403, "The form was sent from another site.") if method == "POST" && !same_origin?

      route(method)
    end

    private

    def route(method)
      case @path
      when "/panel"
        index
      when "/panel/site"
        method == "POST" ? save_site : show_site
      else
        suffix = page_suffix
        return not_found unless suffix

        method == "POST" ? save_page(suffix) : show_page(suffix)
      end
    end

    def page_suffix
      match = @path.match(%r{\A/panel/pages/(.+)\z})
      return if match.nil?

      suffix = match[1]
      return if suffix.empty? || suffix.include?("..") || suffix.start_with?("/")

      suffix
    end

    def index
      render("index", title: "Pages", current: "pages", site: site)
    end

    def show_site(alert: nil, values: nil)
      blueprint = site.blueprint_for("site")
      return missing_blueprint("Site", "site") unless blueprint

      document = site_document
      render("form", form_assigns(
        action: "/panel/site",
        alert: alert,
        blueprint: blueprint,
        body: document.body,
        current: "site",
        extras: extra_fields(blueprint, document.fields),
        file: relative(site_path),
        heading: "Site",
        notice: alert ? nil : notice,
        values: values || display_values(blueprint, document.fields),
        view_url: "/"
      ))
    end

    def save_site
      blueprint = site.blueprint_for("site")
      return missing_blueprint("Site", "site") unless blueprint

      document = site_document
      fields = merge_fields(blueprint, document.fields)
      body = blueprint.body ? submitted_body : document.body
      write_file(site_path, fields, body)
      redirect("/panel/site?saved=1")
    rescue ContentError => error
      show_site(alert: error.message, values: display_values(blueprint, fields))
    end

    def show_page(suffix, alert: nil, values: nil, body: nil)
      page = editable(suffix)
      return not_found unless page

      blueprint = site.blueprint_for(page.template)
      return missing_blueprint(page.title, current_for(page)) unless blueprint

      render("form", form_assigns(
        action: edit_path(page),
        alert: alert,
        blueprint: blueprint,
        body: body.nil? ? page.body : body,
        current: current_for(page),
        extras: extra_fields(blueprint, page.fields),
        file: relative(page.content_path),
        heading: page.title,
        notice: alert ? nil : notice,
        values: values || display_values(blueprint, page.fields),
        view_url: page.url
      ))
    end

    def save_page(suffix)
      page = editable(suffix)
      return not_found unless page

      blueprint = site.blueprint_for(page.template)
      return missing_blueprint(page.title, current_for(page)) unless blueprint

      fields = merge_fields(blueprint, page.fields)
      body = blueprint.body ? submitted_body : page.body
      write_file(page.content_path, fields, body)
      redirect("#{edit_path(page)}?saved=1")
    rescue ContentError => error
      show_page(suffix, alert: error.message, values: display_values(blueprint, fields), body: body)
    end

    def editable(suffix)
      case suffix
      when "home" then site.home
      when "error" then site.error_page
      else site.find("/#{suffix}")
      end
    end

    def edit_path(page)
      return "/panel/pages/home" if page.url == "/"
      return "/panel/pages/error" if page.url.nil?

      "/panel/pages#{page.url}"
    end

    def current_for(page)
      return "home" if page.url == "/"
      return "error" if page.url.nil?

      "pages"
    end

    def form_assigns(assigns)
      assigns.merge(title: assigns[:heading], site: site)
    end

    def missing_blueprint(heading, current)
      render("missing", title: heading, current: current, heading: heading, site: site)
    end

    def not_found
      render("missing", title: "Not found", current: "pages", heading: "Not found", missing: "That page is not in the folder.", site: site, status: 404)
    end

    def site_document
      site_path.file? ? Document.read(site_path) : Document.new({}, "")
    end

    def site_path
      content_root.join("site.md")
    end

    def content_root
      @root.join("content")
    end

    def merge_fields(blueprint, existing)
      incoming = params["fields"]
      incoming = {} unless incoming.is_a?(Hash)
      fields = {}
      blueprint.fields.each do |field|
        fields[field.name] = if incoming.key?(field.name)
          incoming[field.name].to_s
        else
          existing[field.name]
        end
      end
      existing.each { |key, value| fields[key] = value unless fields.key?(key) }
      fields
    end

    def extra_fields(blueprint, fields)
      known = blueprint.fields.map(&:name)
      fields.keys.reject { |key| known.include?(key) }
    end

    def display_values(blueprint, fields)
      blueprint.fields.to_h { |field| [field.name, fields[field.name].to_s] }
    end

    def submitted_body
      params["body"].to_s
    end

    def notice
      params["saved"] == "1" ? "Saved." : nil
    end

    def params
      @request.params
    end

    # A cross-site form post would change the content files.
    def same_origin?
      source = @request.get_header("HTTP_ORIGIN").to_s
      source = @request.get_header("HTTP_REFERER").to_s if source.empty?
      return false if source.empty?

      uri = URI.parse(source)
      uri.scheme == @request.scheme && uri.host == @request.host && uri.port == @request.port
    rescue URI::InvalidURIError
      false
    end

    def write_file(path, fields, body)
      path = Pathname(path)
      raise ContentError, "Refusing to write outside the content directory" unless inside_content?(path)
      raise ContentError, "Refusing to write through a symlink" if path.symlink?

      payload = Document.dump(fields, body)
      temporary = path.dirname.join(".#{path.basename}.tmp")
      File.write(temporary, payload)
      File.rename(temporary, path)
    ensure
      temporary.delete if defined?(temporary) && temporary&.exist? && temporary != path
    end

    def inside_content?(path)
      root = content_root.realpath
      candidate = path.exist? ? path.parent.realpath : path.dirname.realpath
      candidate == root || candidate.to_s.start_with?("#{root}#{File::SEPARATOR}")
    end

    def relative(path)
      Pathname(path).relative_path_from(@root).to_s
    end

    def site
      @site ||= Site.load(@root)
    end

    def render(name, assigns)
      status = assigns.delete(:status) || 200
      path = template_path(name)
      source = File.read(path, encoding: "UTF-8")
      compiled = Herb::Engine.new(source, filename: path.to_s, escape: true).src
      inner = View.new(assigns).render(compiled, path.to_s)
      html(status, layout(inner, title: assigns[:title], current: assigns[:current]))
    end

    def template_path(name)
      File.expand_path("panel/templates/#{name}.html.erb", __dir__)
    end

    def layout(content, title:, current:)
      brand = site.title&.strip
      brand = "Sumi" if brand.nil? || brand.empty?
      <<~HTML
        <!doctype html>
        <html lang="en">
          <head>
            <meta charset="utf-8">
            <meta content="width=device-width, initial-scale=1" name="viewport">
            <title>#{escape(title)} · #{escape(brand)}</title>
            <link href="/panel/assets/panel.css" rel="stylesheet">
          </head>
          <body class="panel">
            <header class="panel-bar">
              <a class="panel-brand" href="/panel">#{escape(brand)}</a>
              <a class="panel-bar-link" href="/">View site</a>
            </header>
            <div class="panel-shell">
              <nav aria-label="Panel" class="panel-nav">
                #{nav_link("/panel", "Pages", current == "pages")}
                #{nav_link("/panel/site", "Site", current == "site")}
                #{nav_link("/panel/pages/home", "Home", current == "home") if site.home}
                #{nav_link("/panel/pages/error", "Error page", current == "error") if site.error_page}
              </nav>
              #{content}
            </div>
          </body>
        </html>
      HTML
    end

    def nav_link(href, label, current)
      if current
        %(<a aria-current="page" class="panel-nav-link" href="#{escape(href)}">#{escape(label)}</a>)
      else
        %(<a class="panel-nav-link" href="#{escape(href)}">#{escape(label)}</a>)
      end
    end

    def escape(value)
      ERB::Util.html_escape(value.to_s)
    end

    def asset
      data = File.binread(File.expand_path("panel/panel.css", __dir__))
      [200, {
        "cache-control" => "no-cache",
        "content-length" => data.bytesize.to_s,
        "content-type" => "text/css; charset=utf-8"
      }, head? ? [] : [data]]
    end

    def html(status, body)
      payload = body.to_s
      [status, {
        "cache-control" => "no-cache",
        "content-length" => payload.bytesize.to_s,
        "content-security-policy" => "base-uri 'none'; default-src 'self'; form-action 'self'; img-src 'self'; style-src 'self'",
        "content-type" => "text/html; charset=utf-8"
      }, head? ? [] : [payload]]
    end

    def text(status, body, headers = {})
      payload = body.to_s
      [status, {
        "cache-control" => "no-cache",
        "content-length" => payload.bytesize.to_s,
        "content-type" => "text/plain; charset=utf-8"
      }.merge(headers), head? ? [] : [payload]]
    end

    def redirect(location)
      [303, {
        "cache-control" => "no-cache",
        "content-length" => "0",
        "content-type" => "text/html; charset=utf-8",
        "location" => location
      }, []]
    end

    def head?
      @request.request_method == "HEAD"
    end

    class View
      def initialize(assigns)
        assigns.each { |key, value| instance_variable_set(:"@#{key}", value) }
      end

      def render(compiled, filename)
        instance_eval(compiled, filename, 1)
      end

      def label(name)
        name.to_s.tr("_", " ").sub(/\A./, &:upcase)
      end

      def tree(pages)
        return "" if pages.nil? || pages.empty?

        items = pages.map { |page| page_item(page) }.join
        %(<ul class="panel-pages">#{items}</ul>)
      end

      def page_item(page)
        href = page.url == "/" ? "/panel/pages/home" : "/panel/pages#{page.url}"
        title = escape(page.title)
        url = page.url ? %(<span class="panel-url">#{escape(page.url)}</span>) : ""
        view = page.url ? %(<a class="panel-view" href="#{escape(page.url)}">View</a>) : ""
        children = tree(page.children)
        %(<li class="panel-page"><a class="panel-page-link" href="#{escape(href)}">#{title}</a>#{url}#{view}#{children}</li>)
      end

      def escape(value)
        ERB::Util.html_escape(value.to_s)
      end
    end
  end
end
