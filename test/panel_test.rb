require "rack/mock"
require "test_helper"

class PanelTest < Minitest::Test
  PAGE = <<~YAML
    fields:
      title:
        type: text
    body:
      type: markdown
  YAML

  def setup
    @root = Sumi::Fixture.site do |site|
      site.file("content/site.md", "---\ntitle: Sumi\n---\n")
      site.page("home/home", "Welcome.")
      site.page("about/about", "About the site.", title: "About <em>", intro: "Hello")
      site.page("1_notes/notes", "Notes.")
      site.page("1_notes/a-leaf/note", "A leaf.")
      site.page("garden/garden", "The garden.")
      site.page("error/error", "Missing.")
      site.template("default", "<%== page.text %>")
      site.template("home", "<p><%= site.title %></p><%== page.text %>")
      site.template("about", "<%== page.text %>")
      site.template("note", "<%== page.text %>")
      %w[about default home note].each { |name| site.blueprint(name, PAGE) }
      site.blueprint("site", "fields:\n  title:\n    type: text\n")
    end
    @app = Sumi::Application.new(root: @root)
  end

  def teardown
    FileUtils.remove_entry(@root) if @root
  end

  def test_lists_pages_in_folder_order
    status, _headers, body = get("/panel")

    assert_equal 200, status
    assert body.index("Notes") < body.index("About")
    assert_includes body, 'href="/panel/pages/notes/a-leaf"'
    assert_includes body, 'href="/panel/site"'
    assert_includes body, "View site"
  end

  def test_edit_form_shows_the_file_and_escapes_the_title
    _status, _headers, body = get("/panel/pages/about")

    assert_includes body, "content/about/about.md"
    assert_includes body, "About &lt;em&gt;"
    refute_includes body, "<em>"
    assert_includes body, "About the site."
    assert_includes body, "intro"
  end

  def test_saving_a_page_writes_that_content_file
    status, headers, _body = post("/panel/pages/about", {
      "fields" => { "title" => "About us" },
      "body" => "A new paragraph."
    })

    assert_equal 303, status
    assert_equal "/panel/pages/about?saved=1", headers["location"]

    document = Sumi::Document.read(@root.join("content/about/about.md"))
    assert_equal "About us", document.fields["title"]
    assert_equal "Hello", document.fields["intro"]
    assert_includes document.body, "A new paragraph."
    assert_includes get("/about")[2], "A new paragraph."
    assert_includes get("/panel/pages/about?saved=1")[2], "Saved."
  end

  def test_saving_the_site_file_changes_the_public_title
    post("/panel/site", { "fields" => { "title" => "Renamed" } })

    document = Sumi::Document.read(@root.join("content/site.md"))
    assert_equal "Renamed", document.fields["title"]
    assert_equal "", document.body
    assert_includes get("/")[2], "Renamed"
  end

  def test_a_page_without_its_own_blueprint_uses_the_default
    _status, _headers, body = get("/panel/pages/garden")

    assert_includes body, "content/garden/garden.md"
    assert_includes body, "The garden."
  end

  def test_refuses_a_form_from_another_site
    status, _headers, _body = post("/panel/pages/about", {
      "fields" => { "title" => "Hacked" },
      "body" => "No."
    }, origin: "https://evil.test")

    assert_equal 403, status
    document = Sumi::Document.read(@root.join("content/about/about.md"))
    assert_equal "About <em>", document.fields["title"]
  end

  def test_refuses_a_form_with_no_origin
    env = Rack::MockRequest.env_for("/panel/pages/about", method: "POST", params: {
      "fields" => { "title" => "Hacked" },
      "body" => "No."
    })
    status, _headers, _body = @app.call(env)

    assert_equal 403, status
  end

  def test_serves_the_panel_stylesheet
    status, headers, body = get("/panel/assets/panel.css")

    assert_equal 200, status
    assert_equal "text/css; charset=utf-8", headers["content-type"]
    assert_includes body, ".panel-title"
  end

  def test_head_has_no_body
    status, headers, body = get("/panel", "HEAD")

    assert_equal 200, status
    assert_equal "", body
    assert headers["content-length"].to_i.positive?
  end

  def test_unknown_panel_page_is_not_the_public_error_page
    status, _headers, body = get("/panel/pages/missing")

    assert_equal 404, status
    assert_includes body, "That page is not in the folder."
    refute_includes body, "template-default"
  end

  def get(path, method = "GET")
    call(Rack::MockRequest.env_for(path, method: method))
  end

  def post(path, params, origin: "http://example.org")
    env = Rack::MockRequest.env_for(path, method: "POST", params: params)
    env["HTTP_ORIGIN"] = origin
    call(env)
  end

  def call(env)
    status, headers, body = @app.call(env)
    [status, headers, body.join]
  end
end
