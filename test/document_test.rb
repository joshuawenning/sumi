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
