require "test_helper"

class BlueprintTest < Minitest::Test
  def test_reads_front_matter_fields_and_a_markdown_body
    blueprint = Sumi::Blueprint.parse(<<~YAML, name: "note")
      fields:
        title:
          type: text
      body:
        type: markdown
    YAML

    assert_equal "note", blueprint.name
    assert_equal "title", blueprint.fields.first.name
    assert_equal "text", blueprint.field("title").type
    assert_equal "markdown", blueprint.body.type
  end

  def test_reads_an_image_field
    blueprint = Sumi::Blueprint.parse(<<~YAML, name: "look")
      fields:
        title:
          type: text
        image:
          type: image
    YAML

    assert_equal "image", blueprint.field("image").type
  end

  def test_reads_a_site_blueprint_with_no_body
    blueprint = Sumi::Blueprint.parse(<<~YAML, name: "site")
      fields:
        title:
          type: text
    YAML

    assert_equal ["title"], blueprint.fields.map(&:name)
    assert_nil blueprint.body
  end

  def test_rejects_a_file_that_is_not_a_mapping
    error = assert_raises(Sumi::ContentError) { Sumi::Blueprint.parse("- title\n") }
    assert_match "mapping", error.message
  end

  def test_rejects_panel_layout
    error = assert_raises(Sumi::ContentError) do
      Sumi::Blueprint.parse(<<~YAML)
        columns:
          main:
            width: 1/1
        fields:
          title:
            type: text
      YAML
    end
    assert_match "unknown columns", error.message
  end

  def test_rejects_an_unknown_field_type
    error = assert_raises(Sumi::ContentError) do
      Sumi::Blueprint.parse(<<~YAML)
        fields:
          title:
            type: html
      YAML
    end
    assert_match "unknown type", error.message
  end

  def test_rejects_a_body_that_is_not_markdown
    error = assert_raises(Sumi::ContentError) do
      Sumi::Blueprint.parse(<<~YAML)
        fields:
          title:
            type: text
        body:
          type: html
      YAML
    end
    assert_match "body has an unknown type", error.message
  end

  def test_rejects_yaml_aliases
    error = assert_raises(Sumi::ContentError) do
      Sumi::Blueprint.parse("fields: &fields\n  title:\n    type: text\nextra: *fields\n")
    end
    assert_match "invalid YAML", error.message
  end

  def test_rejects_invalid_utf8
    Dir.mktmpdir do |dir|
      path = File.join(dir, "about.yml")
      File.binwrite(path, "\xff\xfe".b)
      error = assert_raises(Sumi::ContentError) { Sumi::Blueprint.read(path) }
      assert_match "UTF-8", error.message
    end
  end
end
