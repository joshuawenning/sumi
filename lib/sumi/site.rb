require "pathname"
require_relative "blueprint"
require_relative "document"
require_relative "page"

module Sumi
  # A site root: content/, site/templates/, optional site/blueprints/, and an optional assets/ directory.
  class Site
    attr_reader :home, :error_page, :templates, :body, :blueprints

    def self.load(root)
      root = Pathname(root).expand_path
      content = root.join("content")
      unless content.directory?
        raise ContentError, "No content directory at #{content}"
      end

      new(root, content, root.join("site/templates")).load
    end

    def initialize(root, content, templates)
      @root = root
      @content = content
      @templates = templates
      @by_url = {}
      @blueprints = {}
    end

    def load
      load_blueprints
      site_file = @content.join("site.md")
      document = site_file.file? ? Document.read(site_file) : Document.new({}, "")
      @fields = document.fields
      @body = document.body

      directories, drafts = directories_in(@content)
      home_dir = directories.find { |dir| slug_for(dir.basename.to_s) == "home" }
      error_dir = directories.find { |dir| slug_for(dir.basename.to_s) == "error" }
      others = directories.reject { |dir| dir == home_dir || dir == error_dir }

      @home = build_page(home_dir, parent: nil, url: "/") if home_dir
      top_level = others.map do |dir|
        slug = slug_for(dir.basename.to_s)
        build_page(dir, parent: @home, url: join_url("/", slug))
      end
      @error_page = build_page(error_dir, parent: nil, url: nil) if error_dir

      if @home
        # Top-level pages live next to home, so their drafts live in content/_drafts.
        attach_drafts(@home, drafts)
        @home.freeze_tree
        index(@home)
      else
        top_level.each do |page|
          page.freeze_tree
          index(page)
        end
      end
      @error_page&.freeze_tree
      self
    end

    def title
      value = @fields["title"]
      value.is_a?(String) && !value.strip.empty? ? value : nil
    end

    def [](name)
      @fields[name.to_s]
    end

    # The blueprint for a template name. A missing page blueprint uses default.yml.
    # site.yml describes content/site.md and is not that fallback.
    def blueprint_for(template)
      name = template.to_s
      return @blueprints[name] if @blueprints.key?(name)
      return if name == "site"

      @blueprints["default"]
    end

    def find(path)
      @by_url[path]
    end

    def file_at(path)
      media_at(path) || asset_at(path)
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

    private

    def load_blueprints
      directory = @root.join("site/blueprints")
      loaded = {}
      if directory.directory?
        files = []
        each_entry(directory) do |name, path, stat|
          files << path if stat.file? && name.end_with?(".yml") && !name.start_with?(".")
        end
        files.sort_by! { |path| path.basename.to_s }
        files.each do |path|
          blueprint = Blueprint.read(path)
          loaded[blueprint.name] = blueprint
        end
      end
      @blueprints = loaded.freeze
    end

    def index(page)
      return if page.url.nil? || page.draft?

      if @by_url.key?(page.url)
        raise ContentError, "Two pages resolve to #{page.url}"
      end

      @by_url[page.url] = page
      page.children.each { |child| index(child) }
    end

    def build_page(dir, parent:, url:, draft: false)
      name = dir.basename.to_s
      number, slug = split_name(name)
      markdown = []
      media = []
      directories = []
      drafts = nil
      each_entry(dir) do |entry_name, path, stat|
        if stat.directory?
          if entry_name == "_drafts"
            drafts = path
          elsif !entry_name.start_with?(".")
            directories << path
          end
        elsif stat.file? && entry_name.end_with?(".md")
          markdown << path
        elsif stat.file? && !entry_name.start_with?(".")
          media << path
        end
      end

      file = content_file(dir, markdown)
      document = Document.read(file)
      page = Page.new(
        fields: document.fields,
        body: document.body,
        slug: slug,
        url: draft ? nil : url,
        template: file.basename(".md").to_s,
        parent: parent,
        sort_number: number,
        sort_name: name,
        directory: dir,
        content_path: file,
        draft: draft
      )
      if draft
        parent&.add_draft(page)
      else
        parent&.add_child(page)
      end

      media.sort_by! { |path| path.basename.to_s }
      media.each do |item|
        filename = item.basename.to_s
        page.add_file(Media.new(
          name: filename,
          url: media_url(page.url, filename),
          path: item,
          alt: alt_for(document.fields, filename)
        ))
      end

      directories.each do |child|
        child_slug = slug_for(child.basename.to_s)
        child_url = draft ? nil : join_url(page.url, child_slug)
        build_page(child, parent: page, url: child_url, draft: draft)
      end
      attach_drafts(page, drafts)

      page
    end

    def attach_drafts(page, drafts)
      return unless drafts

      each_entry(drafts) do |name, path, stat|
        next unless stat.directory?
        next if name.start_with?(".") || name == "_drafts"

        build_page(path, parent: page, url: nil, draft: true)
      end
    end

    def directories_in(dir)
      directories = []
      drafts = nil
      each_entry(dir) do |name, path, stat|
        next unless stat.directory?
        next if name.start_with?(".")

        if name == "_drafts"
          drafts = path
        else
          directories << path
        end
      end
      [directories, drafts]
    end

    def each_entry(dir)
      Dir.each_child(dir.to_s) do |name|
        path = dir.join(name)
        stat = File.lstat(path.to_s)
        next if stat.symlink?

        yield name, path, stat
      end
    end

    def content_file(dir, files)
      files.sort_by! { |path| path.basename.to_s }
      if files.empty?
        raise ContentError, "No content file in #{dir}"
      elsif files.size > 1
        names = files.map { |path| path.basename.to_s }.join(", ")
        raise ContentError, "More than one content file in #{dir}: #{names}"
      else
        files.first
      end
    end

    def alt_for(fields, filename)
      alts = fields["alts"]
      if alts.is_a?(Hash)
        text = alts[filename] || alts[filename.to_sym]
        return text if text.is_a?(String) && !text.strip.empty?
      end

      return unless fields["image"] == filename

      alt = fields["alt"]
      alt if alt.is_a?(String) && !alt.strip.empty?
    end

    def media_url(page_url, filename)
      return if page_url.nil?

      join_url(page_url, filename)
    end

    def split_name(name)
      if (match = name.match(/\A(\d+)_(.*)\z/))
        slug = match[2]
        raise ContentError, "Folder #{name} has no name after its number" if slug.empty?

        [match[1].to_i, slug]
      else
        [nil, name]
      end
    end

    def slug_for(name)
      split_name(name).last
    end

    def join_url(parent_url, name)
      return "/#{name}" if parent_url.nil? || parent_url == "/"

      "#{parent_url}/#{name}"
    end

    def media_at(path)
      parent_url, _, name = path.rpartition("/")
      parent_url = "/" if parent_url.empty?
      page = @by_url[parent_url]
      return unless page

      file = page.files.find { |item| item.name == name }
      file&.path
    end

    def asset_at(path)
      return unless path.start_with?("/assets/")

      relative = path.delete_prefix("/assets/")
      return if relative.empty? || relative.split("/").include?("..")

      assets = @root.join("assets")
      return unless assets.directory?

      file = assets.join(relative)
      return unless file.file? && !file.symlink?

      root = assets.realpath
      real = file.realpath
      return unless real.to_s.start_with?(root.to_s + File::SEPARATOR)

      real
    end
  end
end
