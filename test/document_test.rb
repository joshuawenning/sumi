require "test_helper"

class DocumentTest < Minitest::Test
  def test_reads_front_matter_and_body
    document = Sumi::Document.parse(<<~MARKDOWN)
      ---
      title: A leaf
      count: 2
      ---

      A *leaf*.
    MARKDOWN

    assert_equal "A leaf", document.fields["title"]
    assert_equal 2, document.fields["count"]
    assert_equal "A *leaf*.\n", document.body
  end

  def test_reads_a_date
    document = Sumi::Document.parse(<<~MARKDOWN)
      ---
      date: 2026-12-16
      ---
      Hello.
    MARKDOWN

    assert_equal Date.new(2026, 12, 16), document.fields["date"]
  end

  def test_writes_front_matter_and_a_markdown_body
    source = Sumi::Document.dump({ "title" => "A leaf" }, "The prose.")

    assert_equal "---\ntitle: A leaf\n---\n\nThe prose.\n", source
    document = Sumi::Document.parse(source)
    assert_equal "A leaf", document.fields["title"]
    assert_equal "The prose.\n", document.body
  end

  def test_writes_an_empty_body_without_a_blank_prose_line
    source = Sumi::Document.dump({ "title" => "Sumi" }, "")

    assert_equal "---\ntitle: Sumi\n---\n", source
    assert_equal "", Sumi::Document.parse(source).body
  end

  def test_writes_a_title_that_would_break_plain_yaml
    source = Sumi::Document.dump({ "title" => "Note: a leaf" }, "Hi.")

    assert_equal "Note: a leaf", Sumi::Document.parse(source).fields["title"]
  end

  def test_writes_numbers_and_dates_back
    source = Sumi::Document.dump(
      { "title" => "A leaf", "count" => 2, "date" => Date.new(2026, 12, 16) },
      "Hi."
    )
    document = Sumi::Document.parse(source)

    assert_equal "A leaf", document.fields["title"]
    assert_equal 2, document.fields["count"]
    assert_equal Date.new(2026, 12, 16), document.fields["date"]
  end

  def test_rejects_a_file_without_front_matter
    error = assert_raises(Sumi::ContentError) { Sumi::Document.parse("Just prose.\n") }
    assert_match "front matter", error.message
  end

  def test_rejects_front_matter_that_is_not_a_mapping
    error = assert_raises(Sumi::ContentError) { Sumi::Document.parse("---\n- one\n---\n") }
    assert_match "mapping", error.message
  end

  def test_rejects_invalid_utf8
    Dir.mktmpdir do |dir|
      path = File.join(dir, "about.md")
      File.binwrite(path, "\xff\xfe".b)
      error = assert_raises(Sumi::ContentError) { Sumi::Document.read(path) }
      assert_match "UTF-8", error.message
    end
  end
end
