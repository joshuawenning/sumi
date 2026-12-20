require "erb"
require "fileutils"
require "pathname"
require "rack"
require "uri"
require_relative "document"
require_relative "runtime"
require_relative "site"

module Sumi
  # Editorial panel. It reads and writes the site's content files; it does not keep a second store.
  class Panel
    SLUG = /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/

    def initialize(root:, path:, runtime: nil)
      @root = Pathname(root)
      @path = path
      @runtime = runtime || Runtime.new(@root)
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
      when "/panel/new"
        method == "POST" ? create_page : show_new
      else
        suffix = page_suffix
        return not_found unless suffix

        if (match = suffix.match(/\A(.+)\/drafts\/(.+)\z/))
          return route_draft(method, match[1], match[2])
        end

        if (target = suffix[/\A(.+)\/delete\z/, 1])
          return not_found if target.empty?

          return method == "POST" ? destroy_page(target) : confirm_destroy(target)
        end

        if (target = suffix[/\A(.+)\/unpublish\z/, 1])
          return not_found if target.empty? || method != "POST"

          return unpublish_page(target)
        end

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
      render("index", title: "Pages", current: "pages", notice: notice, site: site)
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

    def show_page(suffix, alert: nil, values: nil, body: nil, order: nil, status: 200)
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
        delete_path: page.url == "/" ? nil : "#{edit_path(page)}/delete",
        extras: extra_fields(blueprint, page.fields),
        file: relative(page.content_path),
        heading: page.title,
        notice: alert ? nil : notice,
        order: order.nil? ? page.sort_number&.to_s.to_s : order,
        page: page,
        show_order: movable?(page),
        status: status,
        unpublish_path: unpublishable?(page) ? "#{edit_path(page)}/unpublish" : nil,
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
      destination, message = planned_move(page)
      if message
        return show_page(suffix, alert: message, body: body, order: params["order"].to_s, status: 422, values: display_values(blueprint, fields))
      end

      write_file(page.content_path, fields, body)
      page.directory.rename(destination) if destination
      redirect("#{edit_path(page)}?saved=1")
    rescue ContentError => error
      show_page(suffix, alert: error.message, body: body, order: params["order"].to_s, status: 422, values: display_values(blueprint, fields))
    end

    def show_new(alert: nil, draft: nil)
      draft ||= {
        "order" => "",
        "parent" => params["parent"].to_s,
        "slug" => "",
        "status" => "draft",
        "template" => page_templates.first.to_s,
        "title" => ""
      }
      render("new", form_assigns(
        alert: alert,
        choices: page_choices,
        current: "pages",
        draft: draft,
        heading: "Add a page",
        status: alert ? 422 : 200,
        templates: page_templates
      ))
    end

    def create_page
      draft = {
        "order" => params["order"].to_s.strip,
        "parent" => params["parent"].to_s,
        "slug" => params["slug"].to_s.strip,
        "status" => params["status"].to_s.strip,
        "template" => params["template"].to_s,
        "title" => params["title"].to_s
      }
      draft["status"] = "published" if draft["status"].empty?
      title = draft["title"].strip
      errors = []
      errors << "Give the page a title." if title.empty?
      errors << "Use lowercase letters, numbers, and hyphens for the address." unless draft["slug"].match?(SLUG)
      errors << "Choose published or draft." unless %w[published draft].include?(draft["status"])
      blueprint = site.blueprints[draft["template"]]
      errors << "Choose a template." if blueprint.nil? || draft["template"] == "site"
      parent = locate_parent(draft["parent"])
      errors << "Choose where this page goes." if parent.nil?
      number, order_error = parse_order(draft["order"])
      errors << order_error if order_error

      folder = nil
      parent_page = nil
      if errors.empty?
        directory, parent_page = parent
        if directory == content_root && %w[home error].include?(draft["slug"])
          errors << "That address is already used by the site."
        end
        name = if draft["status"] == "draft" || number.nil?
          draft["slug"]
        else
          "#{number}_#{draft["slug"]}"
        end
        folder_dir = draft["status"] == "draft" ? drafts_directory_for(directory, parent_page) : directory
        folder = folder_dir.join(name)
        errors << "A folder named #{name} is already there." if folder.exist?
      end

      return show_new(alert: errors.join(" "), draft: draft) if errors.any?

      file = folder.join("#{blueprint.name}.md")
      fields = blueprint.fields.to_h { |field| [field.name, field.name == "title" ? title : ""] }
      begin
        folder.mkpath
        write_file(file, fields, "")
      rescue ContentError, SystemCallError => error
        FileUtils.remove_entry(folder) if folder.exist?
        message = error.is_a?(ContentError) ? error.message : "Could not create the folder."
        return show_new(alert: message, draft: draft)
      end

      if draft["status"] == "draft"
        redirect("#{edit_path_for(parent_page, draft["slug"])}?saved=1")
      else
        url = parent_page.url == "/" ? "/#{draft["slug"]}" : "#{parent_page.url}/#{draft["slug"]}"
        redirect("/panel/pages#{url}?saved=1")
      end
    end

    def confirm_destroy(suffix)
      page = editable(suffix)
      return not_found unless page
      return refuse_home if page.url == "/"

      render("delete", form_assigns(
        action: "#{edit_path(page)}/delete",
        cancel: edit_path(page),
        child_count: count_descendants(page),
        current: current_for(page),
        file: relative(page.directory),
        heading: page.title
      ))
    end

    def destroy_page(suffix)
      page = editable(suffix)
      return not_found unless page
      return refuse_home if page.url == "/"

      remove_directory(page.directory)
      redirect("/panel?removed=1")
    rescue ContentError => error
      render("delete", form_assigns(
        action: "#{edit_path(page)}/delete",
        alert: error.message,
        cancel: edit_path(page),
        child_count: count_descendants(page),
        current: current_for(page),
        file: relative(page.directory),
        heading: page.title,
        status: 422
      ))
    end

    def refuse_home
      show_page("home", alert: "The home page stays. It is the front of the site.", status: 422)
    end

    def route_draft(method, parent_suffix, rest)
      if (target = rest[/\A(.+)\/delete\z/, 1])
        return not_found if target.empty?

        return method == "POST" ? destroy_draft(parent_suffix, target) : confirm_destroy_draft(parent_suffix, target)
      end
      if (target = rest[/\A(.+)\/publish\z/, 1])
        return not_found if target.empty? || method != "POST"

        return publish_draft(parent_suffix, target)
      end

      method == "POST" ? save_draft(parent_suffix, rest) : show_draft(parent_suffix, rest)
    end

    def show_draft(parent_suffix, draft_path, alert: nil, values: nil, body: nil, status: 200)
      page = find_draft(parent_suffix, draft_path)
      return not_found unless page

      blueprint = site.blueprint_for(page.template)
      return missing_blueprint(page.title, "pages") unless blueprint

      render("form", form_assigns(
        action: edit_path(page),
        alert: alert,
        blueprint: blueprint,
        body: body.nil? ? page.body : body,
        current: "pages",
        delete_path: "#{edit_path(page)}/delete",
        draft: true,
        extras: extra_fields(blueprint, page.fields),
        file: relative(page.content_path),
        heading: page.title,
        notice: alert ? nil : notice,
        page: page,
        publish_path: page.parent&.draft? ? nil : "#{edit_path(page)}/publish",
        status: status,
        values: values || display_values(blueprint, page.fields)
      ))
    end

    def save_draft(parent_suffix, draft_path)
      page = find_draft(parent_suffix, draft_path)
      return not_found unless page

      blueprint = site.blueprint_for(page.template)
      return missing_blueprint(page.title, "pages") unless blueprint

      fields = merge_fields(blueprint, page.fields)
      body = blueprint.body ? submitted_body : page.body
      write_file(page.content_path, fields, body)
      redirect("#{edit_path(page)}?saved=1")
    rescue ContentError => error
      show_draft(parent_suffix, draft_path, alert: error.message, body: body, status: 422, values: display_values(blueprint, fields))
    end

    def publish_draft(parent_suffix, draft_path)
      page = find_draft(parent_suffix, draft_path)
      return not_found unless page
      if page.parent&.draft?
        return show_draft(parent_suffix, draft_path, alert: "Publish the parent page first.", status: 422)
      end

      number, message = parse_order(params["order"].to_s.strip)
      if message
        return show_draft(parent_suffix, draft_path, alert: message, status: 422)
      end

      directory = publish_directory(page)
      if directory == content_root && %w[home error].include?(page.slug)
        return show_draft(parent_suffix, draft_path, alert: "That address is already used by the site.", status: 422)
      end

      name = number.nil? ? page.slug : "#{number}_#{page.slug}"
      destination = directory.join(name)
      if destination.exist?
        return show_draft(parent_suffix, draft_path, alert: "A folder named #{name} is already there.", status: 422)
      end

      drafts_dir = page.directory.parent
      page.directory.rename(destination)
      remove_empty_drafts(drafts_dir)
      url = page.parent.url == "/" ? "/#{page.slug}" : "#{page.parent.url}/#{page.slug}"
      redirect("/panel/pages#{url}?published=1")
    rescue ContentError => error
      show_draft(parent_suffix, draft_path, alert: error.message, status: 422)
    end

    def confirm_destroy_draft(parent_suffix, draft_path)
      page = find_draft(parent_suffix, draft_path)
      return not_found unless page

      render("delete", form_assigns(
        action: "#{edit_path(page)}/delete",
        cancel: edit_path(page),
        child_count: count_descendants(page),
        current: "pages",
        file: relative(page.directory),
        heading: page.title
      ))
    end

    def destroy_draft(parent_suffix, draft_path)
      page = find_draft(parent_suffix, draft_path)
      return not_found unless page

      parent = page.parent
      remove_directory(page.directory)
      redirect("#{edit_path(parent)}?removed=1")
    rescue ContentError => error
      show_draft(parent_suffix, draft_path, alert: error.message, status: 422)
    end

    def unpublish_page(suffix)
      page = editable(suffix)
      return not_found unless page
      return show_page(suffix, alert: "The home page stays. It is the front of the site.", status: 422) if page.url == "/"
      return show_page(suffix, alert: "The error page stays.", status: 422) if page.url.nil?

      directory = drafts_directory_for(page.directory.parent, page.parent)
      destination = directory.join(page.slug)
      if destination.exist?
        return show_page(suffix, alert: "A draft named #{page.slug} is already there.", status: 422)
      end

      directory.mkpath
      page.directory.rename(destination)
      redirect("#{edit_path_for(page.parent, page.slug)}?unpublished=1")
    end

    def find_draft(parent_suffix, draft_path)
      parent = editable(parent_suffix)
      return unless parent

      segments = draft_path.split("/")
      return if segments.empty? || segments.any? { |segment| segment.empty? || segment == ".." }

      page = parent.drafts.find { |draft| draft.slug == segments.first }
      segments.drop(1).each do |segment|
        return unless page

        page = page.drafts.find { |draft| draft.slug == segment }
      end
      page
    end

    def drafts_directory_for(directory, parent_page)
      if parent_page.url == "/" && directory == content_root
        content_root.join("_drafts")
      else
        directory.join("_drafts")
      end
    end

    def publish_directory(page)
      drafts_dir = page.directory.parent
      return content_root if drafts_dir.basename.to_s == "_drafts" && drafts_dir.parent == content_root

      drafts_dir.parent
    end

    def edit_path_for(parent, slug)
      "/panel/pages/#{parent_suffix(parent)}/drafts/#{slug}"
    end

    def parent_suffix(page)
      return "home" if page.nil? || page.url == "/"
      return "error" if page.url.nil?

      page.url.delete_prefix("/")
    end

    def unpublishable?(page)
      page.url && page.url != "/" && !page.draft?
    end

    def editable(suffix)
      case suffix
      when "home" then site.home
      when "error" then site.error_page
      else site.find("/#{suffix}")
      end
    end

    def edit_path(page)
      return draft_panel_path(page) if page.draft?
      return "/panel/pages/home" if page.url == "/"
      return "/panel/pages/error" if page.url.nil?

      "/panel/pages#{page.url}"
    end

    def draft_panel_path(page)
      ancestor = page.parent
      ancestor = ancestor.parent while ancestor&.draft?
      slugs = []
      current = page
      while current && current != ancestor
        slugs.unshift(current.slug)
        current = current.parent
      end
      "/panel/pages/#{parent_suffix(ancestor)}/drafts/#{slugs.join("/")}"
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
      return "Saved." if params["saved"] == "1"
      return "Published." if params["published"] == "1"
      return "Unpublished." if params["unpublished"] == "1"
      return "Removed." if params["removed"] == "1"

      nil
    end

    def movable?(page)
      page.url && page.url != "/"
    end

    def planned_move(page)
      return [nil, nil] unless movable?(page)
      return [nil, nil] unless params.key?("order")

      number, message = parse_order(params["order"].to_s.strip)
      return [nil, message] if message
      return [nil, nil] if number == page.sort_number

      name = number.nil? ? page.slug : "#{number}_#{page.slug}"
      destination = page.directory.parent.join(name)
      return [nil, "A folder named #{name} is already there."] if destination.exist?

      [destination, nil]
    end

    def parse_order(text)
      return [nil, nil] if text.empty?
      return [nil, "Order must be a whole number."] unless text.match?(/\A[0-9]+\z/)

      [text.to_i, nil]
    end

    def locate_parent(value)
      text = value.to_s.strip
      text = "/" if text.empty?
      return [content_root, site.home] if text == "/" && site.home

      page = site.find(text)
      return unless page&.url

      [page.directory, page]
    end

    def page_templates
      site.blueprints.keys.reject { |name| name == "site" }.sort
    end

    def page_choices
      return [] unless site.home

      choices = [["Home", "/"]]
      walk = lambda do |page, prefix|
        page.children.each do |child|
          next unless child.url

          label = "#{prefix} / #{child.title}"
          choices << [label, child.url]
          walk.call(child, label)
        end
      end
      walk.call(site.home, "Home")
      choices
    end

    def count_descendants(page)
      (page.children + page.drafts).sum { |child| 1 + count_descendants(child) }
    end

    def remove_empty_drafts(directory)
      return unless directory.basename.to_s == "_drafts"
      return unless directory.directory? && !directory.symlink?
      return unless directory.children.empty?

      directory.rmdir
    end

    def remove_directory(directory)
      directory = Pathname(directory)
      raise ContentError, "Refusing to delete a symlink" if directory.symlink?
      raise ContentError, "Refusing to delete outside the content directory" unless inside_content?(directory)

      real = directory.realpath
      raise ContentError, "Refusing to delete the content directory" if real == content_root.realpath

      FileUtils.rm_rf(real)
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
      @site ||= @runtime.site
    end

    def render(name, assigns)
      status = assigns.delete(:status) || 200
      path = template_path(name)
      inner = View.new(assigns).extend(@runtime.compiled_module(path)).render_template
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
        %(<a aria-current="page" class="panel-nav-link panel-nav-link-current" href="#{escape(href)}">#{escape(label)}</a>)
      else
        %(<a class="panel-nav-link" href="#{escape(href)}">#{escape(label)}</a>)
      end
    end

    def escape(value)
      ERB::Util.html_escape(value.to_s)
    end

    def asset
      data = @runtime.read_cached(File.expand_path("panel/panel.css", __dir__))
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

      def label(name)
        name.to_s.tr("_", " ").sub(/\A./, &:upcase)
      end

      def tree(pages)
        return "" if pages.nil? || pages.empty?

        items = pages.map { |page| page_item(page) }.join
        %(<ul class="panel-pages">#{items}</ul>)
      end

      def page_item(page)
        href = edit_href(page)
        title = escape(page.title)
        url = if page.draft?
          %(<span class="panel-url">Draft</span>)
        elsif page.url
          %(<span class="panel-url">#{escape(page.url)}</span>)
        else
          ""
        end
        view = page.url ? %(<a class="panel-view" href="#{escape(page.url)}">View</a>) : ""
        add = page.url ? %(<a class="panel-view" href="/panel/new?parent=#{escape(page.url)}">Add</a>) : ""
        actions = view.empty? && add.empty? ? "" : %(<span class="panel-page-actions">#{view}#{add}</span>)
        children = tree(page.children)
        %(<li class="panel-page"><div class="panel-page-row"><a class="panel-page-link" href="#{escape(href)}">#{title}</a>#{url}#{actions}</div>#{children}#{draft_list(page)}</li>)
      end

      def draft_list(page)
        return "" if page.drafts.nil? || page.drafts.empty?

        items = page.drafts.map { |draft| page_item(draft) }.join
        list = %(<ul class="panel-pages">#{items}</ul>)
        return %(<div class="panel-drafts">#{list}</div>) if page.draft?

        %(<div class="panel-drafts"><p class="panel-drafts-label">Drafts</p>#{list}</div>)
      end

      def edit_href(page)
        return "/panel/pages/home" if page.url == "/"
        return "/panel/pages/error" if page.url.nil? && !page.draft?
        return "/panel/pages#{page.url}" if page.url

        ancestor = page.parent
        ancestor = ancestor.parent while ancestor&.draft?
        slugs = []
        current = page
        while current && current != ancestor
          slugs.unshift(current.slug)
          current = current.parent
        end
        parent = if ancestor.nil? || ancestor.url == "/"
          "home"
        elsif ancestor.url.nil?
          "error"
        else
          ancestor.url.delete_prefix("/")
        end
        "/panel/pages/#{parent}/drafts/#{slugs.join("/")}"
      end

      def escape(value)
        ERB::Util.html_escape(value.to_s)
      end
    end
  end
end
