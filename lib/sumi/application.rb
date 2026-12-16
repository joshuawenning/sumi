require "pathname"
require "rack"
require "rack/mime"
require_relative "panel"
require_relative "renderer"
require_relative "site"

module Sumi
  # Rack application. Point it at a site root that contains content/, site/templates/, and site/blueprints/.
  class Application
    def initialize(root:)
      @root = Pathname(root).expand_path
    end

    def call(env)
      method = env["REQUEST_METHOD"].to_s
      raw = env["PATH_INFO"].to_s
      path = normalize(raw)
      return text_response(400, "Bad request", method) if path.nil?

      if path == "/panel" || path.start_with?("/panel/")
        return Panel.new(root: @root, path: path).call(env)
      end

      unless %w[GET HEAD].include?(method)
        return text_response(405, "Method not allowed", method, "allow" => "GET, HEAD")
      end

      canonical = path == "/home" ? "/" : path
      return redirect(canonical) if raw != canonical

      site = Site.load(@root)
      if (page = site.find(path))
        html = Renderer.new(site.templates).render(page: page, site: site)
        return text_response(200, html, method, "content-type" => "text/html; charset=utf-8")
      end

      if (file = site.file_at(path))
        return file_response(file, method)
      end

      if (error_page = site.error_page)
        html = Renderer.new(site.templates).render(page: error_page, site: site)
        return text_response(404, html, method, "content-type" => "text/html; charset=utf-8")
      end

      text_response(404, "Not found", method, "content-type" => "text/html; charset=utf-8")
    rescue ContentError, TemplateError => error
      text_response(500, error.message, method)
    end

    private

    def normalize(path)
      return nil if path.include?("\0") || path.include?("\\")
      return nil unless path.start_with?("/")

      parts = path.split("/")
      return nil if parts.include?("..")

      parts.reject!(&:empty?)
      return "/" if parts.empty?

      "/#{parts.join("/")}"
    end

    def redirect(location)
      [301, {
        "location" => location,
        "content-type" => "text/html; charset=utf-8",
        "content-length" => "0",
        "cache-control" => "no-cache"
      }, []]
    end

    def text_response(status, body, method, headers = {})
      payload = body.to_s
      type = headers.delete("content-type") || "text/plain; charset=utf-8"
      response_headers = {
        "content-type" => type,
        "content-length" => payload.bytesize.to_s,
        "cache-control" => "no-cache"
      }.merge(headers)
      [status, response_headers, method == "HEAD" ? [] : [payload]]
    end

    def file_response(path, method)
      data = File.binread(path)
      type = Rack::Mime.mime_type(File.extname(path.to_s), "application/octet-stream")
      [200, {
        "content-type" => type,
        "content-length" => data.bytesize.to_s,
        "cache-control" => "no-cache"
      }, method == "HEAD" ? [] : [data]]
    end
  end
end
