require_relative "renderer"
require_relative "site"

module Sumi
  # Remembers the loaded site and compiled templates.
  #
  # A file edit does not change the parent directory's mtime, so a hit checks
  # each file from the last load. Adding or removing a file does change the
  # directory mtime, which is part of that list.
  class Runtime
    def initialize(root)
      @root = Pathname(root).expand_path
      @root_path = @root.to_s
      @mutex = Mutex.new
      @modules = {}
      @files = {}
      @site = nil
      @manifest = nil
    end

    def site
      loaded, manifest = @mutex.synchronize { [@site, @manifest] }
      return loaded if loaded && fresh?(manifest)

      @mutex.synchronize do
        return @site if @site && fresh?(@manifest)

        loaded = nil
        before = nil
        3.times do
          before = build_manifest
          loaded = Site.load(@root)
          manifest = build_manifest
          next unless before && before == manifest

          @manifest = manifest
          @site = loaded
          return loaded
        end
        # The tree changed while it was read. Keep the older stamp so the next request loads again.
        @manifest = before
        @site = loaded
        loaded
      end
    end

    def render(page, site)
      path = template_for(site.templates, page.template)
      View.new(page, site).extend(compiled_module(path)).render_template
    end

    def compiled_module(path)
      key = path.to_s
      @mutex.synchronize do
        token = file_token(key)
        cached = @modules[key]
        return cached[1] if cached && cached[0] == token

        mod = Renderer.compile(key)
        @modules[key] = [token, mod]
        mod
      end
    end

    def read_cached(path)
      key = path.to_s
      @mutex.synchronize do
        token = file_token(key)
        cached = @files[key]
        return cached[1] if cached && cached[0] == token

        data = File.binread(key)
        @files[key] = [token, data]
        data
      end
    end

    private

    def template_for(directory, name)
      dir = directory.to_s
      specific = File.join(dir, "#{name}.html.erb")
      return specific if File.file?(specific)

      fallback = File.join(dir, "default.html.erb")
      return fallback if File.file?(fallback)

      raise TemplateError, "No #{name}.html.erb template and no default.html.erb in #{directory}"
    end

    def fresh?(manifest)
      return false unless manifest

      manifest.each do |path, mode, mtime_i, nsec, size|
        if mode.nil?
          return false if File.exist?(path)
          next
        end

        stat = File.lstat(path)
        return false unless stat.mode == mode && stat.mtime.to_i == mtime_i && stat.mtime.nsec == nsec && stat.size == size
      end
      true
    rescue Errno::ENOENT, Errno::ENOTDIR
      false
    end

    def build_manifest
      content = File.join(@root_path, "content")
      return unless File.directory?(content)

      entries = []
      collect(entries, content)
      blueprints = File.join(@root_path, "site", "blueprints")
      if File.exist?(blueprints)
        collect(entries, blueprints)
      else
        entries << [blueprints, nil, nil, nil, nil]
      end
      entries
    end

    def collect(entries, root)
      stack = [root]
      until stack.empty?
        current = stack.pop
        stat = File.lstat(current)
        entries << [current, stat.mode, stat.mtime.to_i, stat.mtime.nsec, stat.size]
        next unless stat.directory? && !stat.symlink?

        names = Dir.children(current)
        names.sort!
        names.each do |name|
          next if name.start_with?(".") && !name.end_with?(".md")

          stack << File.join(current, name)
        end
      end
    end

    def file_token(path)
      stat = File.stat(path)
      [stat.mtime.to_i, stat.mtime.nsec, stat.size]
    end
  end
end
