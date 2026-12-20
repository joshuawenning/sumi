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

  def test_adds_a_page_as_a_folder_and_a_content_file
    status, headers, _body = post("/panel/new", {
      "order" => "",
      "parent" => "/notes",
      "slug" => "second-leaf",
      "template" => "note",
      "title" => "Second"
    })

    assert_equal 303, status
    assert_equal "/panel/pages/notes/second-leaf?saved=1", headers["location"]
    document = Sumi::Document.read(@root.join("content/1_notes/second-leaf/note.md"))
    assert_equal "Second", document.fields["title"]
    assert_equal "", document.body
    assert_equal 200, get("/notes/second-leaf")[0]
  end

  def test_adds_a_numbered_page_beside_the_main_pages
    post("/panel/new", {
      "order" => "4",
      "parent" => "/",
      "slug" => "workshop",
      "template" => "default",
      "title" => "Workshop"
    })

    assert File.file?(@root.join("content/4_workshop/default.md"))
    assert_equal 200, get("/workshop")[0]
  end

  def test_rejects_an_address_that_is_not_a_slug
    status, _headers, body = post("/panel/new", {
      "order" => "",
      "parent" => "/notes",
      "slug" => "../secret",
      "template" => "note",
      "title" => "Bad"
    })

    assert_equal 422, status
    assert_includes body, "lowercase"
    refute File.exist?(@root.join("content/secret"))
    refute File.exist?(@root.join("secret"))
  end

  def test_changes_order_by_renaming_the_folder
    post("/panel/pages/notes", {
      "body" => "Notes.",
      "fields" => { "title" => "Notes" },
      "order" => "3"
    })

    assert File.directory?(@root.join("content/3_notes"))
    refute File.directory?(@root.join("content/1_notes"))
    assert_includes get("/notes/a-leaf")[2], "A leaf."
  end

  def test_removing_a_page_deletes_its_folder
    assert_equal 200, get("/panel/pages/notes/delete")[0]
    assert File.directory?(@root.join("content/1_notes"))

    status, headers, _body = post("/panel/pages/notes/delete", {})

    assert_equal 303, status
    assert_equal "/panel?removed=1", headers["location"]
    refute File.exist?(@root.join("content/1_notes"))
    assert_equal 404, get("/notes")[0]
    assert_includes get("/panel?removed=1")[2], "Removed."
  end

  def test_refuses_to_remove_the_home_page
    status, _headers, body = post("/panel/pages/home/delete", {})

    assert_equal 422, status
    assert_includes body, "home page stays"
    assert File.directory?(@root.join("content/home"))
  end

  def test_a_new_page_starts_as_a_draft
    _status, _headers, body = get("/panel/new")

    assert_includes body, 'selected value="draft"'

    status, headers, _body = post("/panel/new", {
      "order" => "4",
      "parent" => "/notes",
      "slug" => "second-leaf",
      "status" => "draft",
      "template" => "note",
      "title" => "Second"
    })

    assert_equal 303, status
    assert_equal "/panel/pages/notes/drafts/second-leaf?saved=1", headers["location"]
    assert File.file?(@root.join("content/1_notes/_drafts/second-leaf/note.md"))
    refute File.exist?(@root.join("content/1_notes/4_second-leaf"))
    assert_equal 404, get("/notes/second-leaf")[0]

    _status, _headers, editor = get("/panel/pages/notes/drafts/second-leaf")
    assert_includes editor, "This page is a draft."
    assert_includes editor, "content/1_notes/_drafts/second-leaf/note.md"
    assert_includes editor, 'action="/panel/pages/notes/drafts/second-leaf/publish"'
    assert_includes get("/panel")[2], 'href="/panel/pages/notes/drafts/second-leaf"'
  end

  def test_saving_a_draft_writes_its_file_and_leaves_it_unpublished
    post("/panel/new", {
      "parent" => "/",
      "slug" => "workshop",
      "status" => "draft",
      "template" => "default",
      "title" => "Workshop"
    })

    status, headers, _body = post("/panel/pages/home/drafts/workshop", {
      "body" => "Still private.",
      "fields" => { "title" => "Workshop notes" }
    })

    assert_equal 303, status
    assert_equal "/panel/pages/home/drafts/workshop?saved=1", headers["location"]
    document = Sumi::Document.read(@root.join("content/_drafts/workshop/default.md"))
    assert_equal "Workshop notes", document.fields["title"]
    assert_includes document.body, "Still private."
    assert_equal 404, get("/workshop")[0]
    assert_includes get("/panel/pages/home/drafts/workshop?saved=1")[2], "Saved."
  end

  def test_publishing_a_draft_moves_the_folder_into_the_site
    post("/panel/new", {
      "parent" => "/notes",
      "slug" => "second-leaf",
      "status" => "draft",
      "template" => "note",
      "title" => "Second"
    })

    status, headers, _body = post("/panel/pages/notes/drafts/second-leaf/publish", { "order" => "2" })

    assert_equal 303, status
    assert_equal "/panel/pages/notes/second-leaf?published=1", headers["location"]
    assert File.file?(@root.join("content/1_notes/2_second-leaf/note.md"))
    refute File.exist?(@root.join("content/1_notes/_drafts"))
    assert_equal 200, get("/notes/second-leaf")[0]
    assert_includes get("/panel/pages/notes/second-leaf?published=1")[2], "Published."
  end

  def test_publishing_refuses_to_replace_a_folder
    post("/panel/new", {
      "parent" => "/notes",
      "slug" => "a-leaf",
      "status" => "draft",
      "template" => "note",
      "title" => "Hidden leaf"
    })

    status, _headers, body = post("/panel/pages/notes/drafts/a-leaf/publish", { "order" => "" })

    assert_equal 422, status
    assert_includes body, "already there"
    assert File.file?(@root.join("content/1_notes/_drafts/a-leaf/note.md"))
    assert_includes get("/notes/a-leaf")[2], "A leaf."
  end

  def test_unpublishing_moves_the_folder_into_drafts
    assert_includes get("/panel/pages/notes")[2], 'action="/panel/pages/notes/unpublish"'

    status, headers, _body = post("/panel/pages/notes/unpublish", {})

    assert_equal 303, status
    assert_equal "/panel/pages/home/drafts/notes?unpublished=1", headers["location"]
    assert File.file?(@root.join("content/_drafts/notes/notes.md"))
    assert File.file?(@root.join("content/_drafts/notes/a-leaf/note.md"))
    refute File.exist?(@root.join("content/1_notes"))
    assert_equal 404, get("/notes")[0]
    assert_equal 404, get("/notes/a-leaf")[0]
    assert_includes get("/panel/pages/home/drafts/notes?unpublished=1")[2], "Unpublished."
  end

  def test_a_page_inside_a_draft_stays_off_the_site
    post("/panel/pages/notes/unpublish", {})

    status, _headers, body = get("/panel/pages/home/drafts/notes/a-leaf")

    assert_equal 200, status
    assert_includes body, "This page is a draft."
    refute_includes body, ">Publish<"

    status, _headers, body = post("/panel/pages/home/drafts/notes/a-leaf/publish", { "order" => "" })

    assert_equal 422, status
    assert_includes body, "Publish the parent page first."
    assert_equal 404, get("/notes/a-leaf")[0]
  end

  def test_publishing_a_parent_brings_its_pages_back
    post("/panel/pages/notes/unpublish", {})
    post("/panel/pages/home/drafts/notes/publish", { "order" => "3" })

    assert File.file?(@root.join("content/3_notes/a-leaf/note.md"))
    assert_includes get("/notes/a-leaf")[2], "A leaf."
  end

  def test_refuses_to_unpublish_home_and_the_error_page
    home = get("/panel/pages/home")
    error = get("/panel/pages/error")

    refute_includes home[2], ">Unpublish<"
    refute_includes error[2], ">Unpublish<"

    status, _headers, body = post("/panel/pages/home/unpublish", {})
    assert_equal 422, status
    assert_includes body, "home page stays"

    status, _headers, body = post("/panel/pages/error/unpublish", {})
    assert_equal 422, status
    assert_includes body, "error page stays"
    assert File.directory?(@root.join("content/home"))
    assert File.directory?(@root.join("content/error"))
  end

  def test_removing_a_draft_deletes_its_folder
    post("/panel/new", {
      "parent" => "/notes",
      "slug" => "second-leaf",
      "status" => "draft",
      "template" => "note",
      "title" => "Second"
    })

    status, headers, _body = post("/panel/pages/notes/drafts/second-leaf/delete", {})

    assert_equal 303, status
    assert_equal "/panel/pages/notes?removed=1", headers["location"]
    refute File.exist?(@root.join("content/1_notes/_drafts/second-leaf"))
    assert_includes get("/panel/pages/notes?removed=1")[2], "Removed."
  end

  def test_an_image_field_lists_the_files_beside_the_page
    png = [
      "89504e470d0a1a0a0000000d4948445200000001000000010806000000" \
      "1f15c4890000000a49444154789c63000100000500010d0a2db40000000049454e44ae426082"
    ].pack("H*")
    root = Sumi::Fixture.site do |site|
      site.file("content/site.md", "---\ntitle: Sumi\n---\n")
      site.page("home/home", "Welcome.")
      site.page("look/look", "Look.", title: "Look", image: "cover.png")
      site.file("content/look/cover.png", png)
      site.template("default", "<%== page.text %>")
      site.template("home", "<%== page.text %>")
      site.template("look", "<%== page.text %>")
      site.blueprint("default", PAGE)
      site.blueprint("home", PAGE)
      site.blueprint("look", "fields:\n  title:\n    type: text\n  image:\n    type: image\nbody:\n  type: markdown\n")
      site.blueprint("site", "fields:\n  title:\n    type: text\n")
    end
    app = Sumi::Application.new(root: root)
    status, _headers, body = app.call(Rack::MockRequest.env_for("/panel/pages/look"))
    html = body.join

    assert_equal 200, status
    assert_includes html, '<select class="field-control" id="field-image" name="fields[image]">'
    assert_includes html, '<option selected value="cover.png">cover.png</option>'
  ensure
    FileUtils.remove_entry(root) if root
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
