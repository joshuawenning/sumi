require "test_helper"

class SiteTest < Minitest::Test
  def teardown
    FileUtils.remove_entry(@root) if @root
  end

  def test_maps_folders_to_urls_and_orders_siblings
    @root = Sumi::Fixture.site do |site|
      site.file("content/site.md", "---\ntitle: Sumi\n---\n")
      site.page("home/home", "Welcome.")
      site.page("10_c/c", "C.")
      site.page("2_b/b", "B.")
      site.page("1_a/a", "A.")
      site.page("z/z", "Z.")
      site.page("1_a/child/note", "Nested.")
      site.page("error/error", "Missing.")
    end

    site = Sumi::Site.load(@root)

    assert_equal "Sumi", site.title
    assert_equal "/", site.home.url
    assert_equal %w[a b c z], site.home.children.map(&:slug)
    assert_equal "/a/child", site.find("/a/child").url
    assert_equal "note", site.find("/a/child").template
    assert_nil site.find("/error")
    assert_equal "Missing.", site.error_page.body.strip
  end

  def test_home_subfolder_and_sibling_are_both_children
    @root = Sumi::Fixture.site do |site|
      site.page("home/home", "Welcome.")
      site.page("home/1_inside/inside", "Inside.")
      site.page("2_outside/outside", "Outside.")
    end

    home = Sumi::Site.load(@root).home

    assert_equal ["/inside", "/outside"], home.children.map(&:url)
  end

  def test_media_stays_beside_the_page
    @root = Sumi::Fixture.site do |site|
      site.page("home/home", "Welcome.")
      site.page("about/about", "About.")
      site.file("content/about/portrait.svg", "<svg></svg>")
    end

    page = Sumi::Site.load(@root).find("/about")

    assert_equal "/about/portrait.svg", page.files.first.url
    assert_equal @root.join("content/about"), page.directory
    assert_equal @root.join("content/about/about.md"), page.content_path
  end

  def test_a_page_names_its_cover_and_lists_the_other_images
    png = [
      "89504e470d0a1a0a0000000d4948445200000002000000030806000000" \
      "9d7408660000000a49444154789c6360000002000100" \
      "05fe02fe0000000049454e44ae426082"
    ].pack("H*")
    @root = Sumi::Fixture.site do |site|
      site.page("home/home", "Welcome.")
      site.page("look/look", "Look.", title: "Look", image: "b-cover.png", alt: "The cover", alts: { "a-detail.png" => "A detail" })
      site.file("content/look/a-detail.png", png)
      site.file("content/look/b-cover.png", png)
      site.file("content/look/notes.txt", "not an image")
    end

    page = Sumi::Site.load(@root).find("/look")

    assert_equal ["a-detail.png", "b-cover.png"], page.images.map(&:name)
    assert_equal "b-cover.png", page.image.name
    assert_equal ["b-cover.png", "a-detail.png"], page.gallery.map(&:name)
    assert_equal "The cover", page.image.alt
    assert_equal "A detail", page.file("a-detail.png").alt
    assert_equal 2, page.image.width
    assert_equal 3, page.image.height
    assert_equal 3, page.files.size
    assert_nil page.file("notes.txt").width
  end

  def test_reads_a_field_as_a_method
    @root = Sumi::Fixture.site do |site|
      site.page("home/home", "Welcome.", title: "Home", intro: "Hello")
    end

    page = Sumi::Site.load(@root).home

    assert_equal "Hello", page.intro
    assert_equal "Hello", page["intro"]
  end

  def test_drafts_stay_out_of_the_url_tree
    @root = Sumi::Fixture.site do |site|
      site.page("home/home", "Welcome.")
      site.page("1_notes/notes", "Notes.")
      site.page("1_notes/_drafts/secret/note", "Hidden.")
      site.page("_drafts/workshop/default", "Workshop.")
      site.file("content/1_notes/_drafts/secret/portrait.svg", "<svg></svg>")
    end

    site = Sumi::Site.load(@root)
    notes = site.find("/notes")

    assert_nil site.find("/notes/secret")
    assert_nil site.find("/workshop")
    assert_nil site.find("/_drafts")
    assert_nil site.file_at("/notes/secret/portrait.svg")
    refute_includes site.home.children.map(&:slug), "workshop"
    refute_includes notes.children.map(&:slug), "secret"
    assert_equal ["secret"], notes.drafts.map(&:slug)
    assert notes.drafts.first.draft?
    assert_equal "Hidden.", notes.drafts.first.body.strip
    assert_equal ["workshop"], site.home.drafts.map(&:slug)
  end

  def test_refuses_two_pages_with_the_same_url
    @root = Sumi::Fixture.site do |site|
      site.page("home/home", "Welcome.")
      site.page("1_about/about", "One.")
      site.page("2_about/about", "Two.")
    end

    error = assert_raises(Sumi::ContentError) { Sumi::Site.load(@root) }
    assert_match "/about", error.message
  end

  def test_a_blueprint_uses_the_template_name_and_default_covers_the_rest
    @root = Sumi::Fixture.site do |site|
      site.file("content/site.md", "---\ntitle: Sumi\n---\n")
      site.page("home/home", "Welcome.")
      site.page("about/about", "About.")
      site.page("garden/garden", "Garden.")
      site.blueprint("about", <<~YAML)
        fields:
          title:
            type: text
        body:
          type: markdown
      YAML
      site.blueprint("default", <<~YAML)
        fields:
          title:
            type: text
        body:
          type: markdown
      YAML
      site.blueprint("site", <<~YAML)
        fields:
          title:
            type: text
      YAML
    end

    site = Sumi::Site.load(@root)

    assert_equal "about", site.blueprint_for("about").name
    assert_equal "text", site.blueprint_for("about").field("title").type
    assert_equal "markdown", site.blueprint_for("about").body.type
    assert_equal "default", site.blueprint_for("home").name
    assert_equal "default", site.blueprint_for("garden").name
    assert_equal "site", site.blueprint_for("site").name
    assert_nil site.blueprint_for("site").body
  end

  def test_a_site_without_blueprints_still_loads
    @root = Sumi::Fixture.site do |site|
      site.page("home/home", "Welcome.")
    end

    site = Sumi::Site.load(@root)

    assert_empty site.blueprints
    assert_nil site.blueprint_for("home")
  end

  def test_refuses_an_unknown_blueprint_field_type
    @root = Sumi::Fixture.site do |site|
      site.page("home/home", "Welcome.")
      site.blueprint("home", "fields:\n  title:\n    type: html\n")
    end

    error = assert_raises(Sumi::ContentError) { Sumi::Site.load(@root) }
    assert_match "unknown type", error.message
  end

  def test_refuses_two_content_files_in_one_folder
    @root = Sumi::Fixture.site do |site|
      site.page("home/home", "Welcome.")
      site.page("about/about", "One.")
      site.page("about/other", "Two.")
    end

    error = assert_raises(Sumi::ContentError) { Sumi::Site.load(@root) }
    assert_match "More than one content file", error.message
  end
end
