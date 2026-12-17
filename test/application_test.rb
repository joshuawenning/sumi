require "rack/mock"
require "test_helper"

class ApplicationTest < Minitest::Test
  def setup
    @root = Sumi::Fixture.site do |site|
      site.file("content/site.md", "---\ntitle: Sumi\n---\n")
      site.page("home/home", "A *folder* is a page.")
      site.page("about/about", "About <script>alert(1)</script>.", title: "About <em>")
      site.file("content/about/portrait.svg", "<svg></svg>\n")
      site.page("1_notes/notes", "Notes.")
      site.page("1_notes/a-leaf/note", "A leaf.")
      site.page("garden/garden", "The garden.")
      site.page("error/error", "That page is not in the folder.")
      site.file("assets/site.css", "body { margin: 0; }\n")
      site.template("default", "<%== page.text %>")
      site.template("home", "<p class=\"home\"><%== page.text %></p>")
      site.template("about", "<img src=\"<%= page.files.first.url %>\" alt=\"<%= page.title %>\">")
    end
    @app = Sumi::Application.new(root: @root)
  end

  def teardown
    FileUtils.remove_entry(@root) if @root
  end

  def test_renders_the_home_page_with_its_template
    status, _headers, body = get("/")

    assert_equal 200, status
    assert_includes body, 'class="template-home"'
    assert_includes body, "<em>folder</em>"
  end

  def test_selects_a_template_and_escapes_the_title
    status, _headers, body = get("/about")

    assert_equal 200, status
    assert_includes body, 'class="template-about"'
    assert_includes body, "About &lt;em&gt;"
    refute_includes body, "<script>"
    assert_includes body, 'src="/about/portrait.svg"'
  end

  def test_falls_back_to_the_default_template
    _status, _headers, body = get("/garden")

    assert_includes body, 'class="template-default"'
    assert_includes body, "The garden."
  end

  def test_serves_media_and_assets
    status, headers, body = get("/about/portrait.svg")
    assert_equal 200, status
    assert_equal "image/svg+xml", headers["content-type"]
    assert_equal "<svg></svg>\n", body

    status, headers, body = get("/assets/site.css")
    assert_equal 200, status
    assert_equal "text/css", headers["content-type"]
    assert_includes body, "margin"
  end

  def test_renders_the_error_page_for_an_unknown_url
    status, _headers, body = get("/missing")

    assert_equal 404, status
    assert_includes body, "That page is not in the folder."
  end

  def test_redirects_to_the_canonical_path
    status, headers, _body = get("/about/")
    assert_equal 301, status
    assert_equal "/about", headers["location"]

    status, headers, _body = get("/home")
    assert_equal 301, status
    assert_equal "/", headers["location"]
  end

  def test_head_has_no_body
    status, headers, body = get("/", "HEAD")

    assert_equal 200, status
    assert_equal "", body
    assert headers["content-length"].to_i.positive?
  end

  def test_refuses_other_methods
    status, headers, _body = get("/", "POST")

    assert_equal 405, status
    assert_equal "GET, HEAD", headers["allow"]
  end

  def test_reads_the_directory_again_on_the_next_request
    assert_includes get("/")[2], "A <em>folder</em>"

    File.write(@root.join("content/home/home.md"), "---\ntitle: Home\n---\n\nChanged.\n")

    body = get("/")[2]
    assert_includes body, "Changed."
    refute_includes body, "folder"
  end

  def test_reads_a_changed_template_on_the_next_request
    assert_includes get("/")[2], "template-home"

    File.write(@root.join("site/templates/home.html.erb"), "<p class=\"replaced\">Home</p>")

    body = get("/")[2]
    assert_includes body, "replaced"
    refute_includes body, "template-home"
  end

  def test_reports_a_missing_template
    FileUtils.remove_entry(@root)
    @root = Sumi::Fixture.site do |site|
      site.page("home/home", "Welcome.")
    end
    @app = Sumi::Application.new(root: @root)

    status, _headers, body = get("/")

    assert_equal 500, status
    assert_match "default.html.erb", body
  end

  def get(path, method = "GET")
    status, headers, body = @app.call(Rack::MockRequest.env_for(path, method: method))
    [status, headers, body.join]
  end
end
