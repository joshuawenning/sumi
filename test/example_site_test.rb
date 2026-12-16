require "rack/mock"
require "test_helper"

class ExampleSiteTest < Minitest::Test
  def setup
    root = File.expand_path("../example", __dir__)
    @app = Sumi::Application.new(root: root)
  end

  def test_home_lists_pages_in_folder_order
    status, _headers, body = get("/")

    assert_equal 200, status
    assert_includes body, "template-home"
    assert_includes body, "A folder is a page."
    assert body.index('href="/notes"') < body.index('href="/about"')
    assert body.index('href="/about"') < body.index('href="/garden"')
  end

  def test_about_uses_its_template_and_the_file_beside_it
    _status, _headers, body = get("/about")

    assert_includes body, "template-about"
    assert_includes body, 'src="/about/portrait.svg"'

    status, headers, portrait = get("/about/portrait.svg")
    assert_equal 200, status
    assert_equal "image/svg+xml", headers["content-type"]
    assert_includes portrait, "<svg"
  end

  def test_a_page_without_a_template_uses_the_default
    _status, _headers, body = get("/garden")

    assert_includes body, "template-default"
    assert_includes body, "falls back to the default template"
  end

  def test_a_nested_page_uses_the_content_file_name
    _status, _headers, body = get("/notes/a-leaf")

    assert_includes body, "template-note"
    assert_includes body, 'href="/notes"'
  end

  def test_blueprints_match_the_content_files
    root = Pathname(File.expand_path("../example", __dir__))
    site = Sumi::Site.load(root)

    Dir.glob(root.join("content/**/*.md")).each do |file|
      path = Pathname(file)
      document = Sumi::Document.read(path)
      name = path.basename(".md").to_s
      blueprint = site.blueprint_for(name)
      expected = site.blueprints.key?(name) ? name : "default"

      assert blueprint, name
      assert_equal expected, blueprint.name, name
      assert_equal document.fields.keys, blueprint.fields.map(&:name), name
      if document.body.strip.empty?
        assert_nil blueprint.body, name
      else
        assert_equal "markdown", blueprint.body.type, name
      end
    end
  end

  def test_each_template_has_a_blueprint_with_its_name
    root = Pathname(File.expand_path("../example", __dir__))
    site = Sumi::Site.load(root)

    Dir.glob(root.join("site/templates/*.html.erb")).each do |file|
      name = File.basename(file, ".html.erb")
      assert_equal name, site.blueprints.fetch(name).name
    end
  end

  def test_the_panel_lists_pages_from_the_content_directory
    status, _headers, body = get("/panel")

    assert_equal 200, status
    assert_includes body, "A leaf"
    assert_includes body, "Another leaf"
    assert_includes body, 'href="/panel/assets/panel.css"'
    assert_includes body, 'href="/panel/pages/notes/a-leaf"'
    assert_includes body, 'href="/panel/pages/notes/drafts/another-leaf"'
    refute_includes body, 'href="/notes/another-leaf"'
  end

  def test_a_draft_is_not_on_the_public_site
    status, _headers, body = get("/notes/another-leaf")

    assert_equal 404, status
    refute_includes body, "This note is a draft."
    refute_includes get("/")[2], "Another leaf"
  end

  def test_an_unknown_url_renders_the_error_page
    status, _headers, body = get("/missing")

    assert_equal 404, status
    assert_includes body, "That page is not in the folder."
  end

  def get(path)
    status, headers, body = @app.call(Rack::MockRequest.env_for(path))
    [status, headers, body.join]
  end
end
