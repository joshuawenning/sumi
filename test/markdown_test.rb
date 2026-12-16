require "test_helper"

class MarkdownTest < Minitest::Test
  def render(source)
    Sumi::Markdown.to_html(source)
  end

  def test_renders_markdown
    html = render("A *leaf* and [Sumi](https://example.com?a=1&b=2)")

    assert_includes html, "<em>leaf</em>"
    assert_includes html, '<a href="https://example.com?a=1&amp;b=2">Sumi</a>'
  end

  def test_escapes_raw_html_and_code
    html = render("A <script>alert(1)</script> and `a < b`")

    refute_includes html, "<script>"
    assert_includes html, "&lt;script&gt;"
    assert_includes html, "<code>a &lt; b</code>"
  end

  def test_drops_javascript_urls
    html = render("[x](javascript:alert(1)) and ![alt](javascript:alert(1))")

    refute_includes html, "javascript:"
    assert_includes html, "x"
    assert_includes html, "alt"
  end
end
