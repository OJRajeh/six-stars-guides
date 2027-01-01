require "minitest/autorun"
require_relative "verify"

class VerifyTest < Minitest::Test
  GUIDE = <<~HTML
    <main>
      <p>Last checked November 25, 2026.</p>
      <p>Six Stars is unofficial and not affiliated with Rockstar Games or Take-Two.</p>
      <p>Source: <a href="https://example.org/report">Independent report</a></p>
      <p><a href="https://apps.apple.com/app">Download</a></p>
    </main>
  HTML

  def assert_rejected(reason)
    _, error = capture_io { assert_raises(SystemExit) { yield } }
    assert_includes error, reason
  end

  def test_citations_disclosures_and_dates
    check = ->(html) { check_content("guide.md", Nokogiri::HTML(html), "example.io") }
    check.call(GUIDE)
    check.call(GUIDE.sub("<main>", "<main><p>Six Stars is unofficial.</p>"))
    assert_rejected("external citation") { check.call(GUIDE.sub("example.org", "apps.apple.com")) }
    assert_rejected("source note") { check.call(GUIDE.sub("Source:", "")) }
    assert_rejected("disclosure") { check.call(GUIDE.sub("unofficial", "official")) }
    assert_rejected("disclosure") { check.call(GUIDE.sub("not affiliated", "affiliated")) }
    assert_rejected("date") { check.call(GUIDE.sub("November 25, 2026", "")) }
  end

  def test_nested_guide_requires_front_matter
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        Dir.mkdir("guides")
        File.write("guides/new.md", "No metadata")
        assert_rejected("guides/new.md: missing front matter") { check_metadata(guide_files) }
      end
    end
  end

  def test_metadata_and_duplicate_urls
    Dir.mktmpdir do |dir|
      a, b = %w[a.md b.md].map { |name| File.join(dir, name) }
      metadata = "---\nlayout: page\ntitle: Title\ndescription: Test\npermalink: /a/\n---\n"
      File.write(a, metadata)
      File.write(b, metadata)
      assert_rejected("duplicate URL") { check_metadata([a, b]) }
      File.write(a, metadata.sub("description: Test", ""))
      assert_rejected("missing description") { check_metadata([a]) }
      File.write(a, metadata.sub("Test", "Test: invalid YAML"))
      assert_raises(Psych::SyntaxError) { check_metadata([a]) }
    end
  end

  def test_local_links
    root = Addressable::URI.parse("https://example.io/guides/")
    Dir.mktmpdir do |dir|
      index = File.join(dir, "index.html")
      File.write(index, '<h1 id="top">Home</h1>')
      check = lambda do |href|
        doc = Nokogiri::HTML(%(<a href="#{href}">Link</a>))
        check_links(doc, root.join("a/"), root, "index.html" => index, "other/index.html" => index)
      end
      check.call("../?q=test#top")
      check.call("/guides/other#top")
      check.call("/guides")
      check.call("https://external.example/test")
      assert_rejected("broken internal link") { check.call("/guides/missing/") }
      assert_rejected("broken internal link") { check.call("/missing-baseurl/") }
      assert_rejected("missing anchor") { check.call("../#missing") }
    end
  end
end
