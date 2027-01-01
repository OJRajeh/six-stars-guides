require "github-pages"
require "nokogiri"
require "addressable/uri"
require "tmpdir"

def check_metadata(files)
  routes = {}
  files.each do |file|
    front = File.read(file)[/\A---\r?\n(.*?)^---[ \t]*\r?$/m, 1]
    abort "#{file}: missing front matter" unless front
    data = YAML.safe_load(front, filename: file)
    abort "#{file}: front matter must be a mapping" unless data.is_a?(Hash)
    %w[layout title description].each do |key|
      value = data[key]
      abort "#{file}: missing #{key}" unless value.is_a?(String) && !value.strip.empty?
    end

    route = data.fetch("permalink", file == "index.md" ? "/" : nil)
    unless route.is_a?(String) && route.match?(%r{\A/(?:[\w-]+/)*\z})
      abort "#{file}: expected a directory permalink such as /guide/"
    end
    abort "#{file}: duplicate URL #{route} with #{routes[route]}" if routes.key?(route)
    routes[route] = file
  end
  routes
end

def check_content(file, doc, host)
  paragraphs = doc.css("main p").map { |p| p.text.strip }
  disclosure = paragraphs.any? do |p|
    p.include?("Six Stars") && p.match?(/\bunofficial\b/i) &&
      p.match?(/not affiliated with Rockstar Games or Take-Two/i)
  end
  unless disclosure
    abort "#{file}: missing unofficial status or non-affiliation disclosure"
  end
  return if file == "index.md"

  unless paragraphs.any? { |p| p.match?(/\b(?:checked|reported as of) [A-Z][a-z]+ \d{1,2}, \d{4}\b/i) }
    abort "#{file}: missing checked or reported date"
  end

  citation = doc.css("main a[href]").any? do |link|
    url = Addressable::URI.parse(link["href"])
    url.scheme == "https" && url.host && ![host, "apps.apple.com"].include?(url.host.downcase) &&
      !link.text.strip.empty?
  end
  unless citation && paragraphs.any? { |p| p.match?(/\ASources?:\s+\S/i) }
    abort "#{file}: expected a source note and an external citation other than the App Store"
  end
end

def check_links(doc, current, root, output)
  doc.css("a[href], link[href], img[src], script[src]").each do |node|
    href = node["href"] || node["src"]
    url = current.join(href).normalize
    next unless url.host == root.host

    path = Addressable::URI.unencode(url.path)
    relative = path == root.path.chomp("/") ? "" : path.delete_prefix(root.path)
    relative = relative.empty? ? "index.html" : "#{relative.chomp('/')}/index.html" unless output.key?(relative)
    unless (path.start_with?(root.path) || path == root.path.chomp("/")) && output.key?(relative)
      abort "#{current.path}: broken internal link #{href}"
    end
    next if url.fragment.to_s.empty? || !relative.end_with?(".html")

    target = Nokogiri::HTML(File.read(output.fetch(relative)))
    fragment = Addressable::URI.unencode(url.fragment)
    unless target.css("[id]").any? { |element| element["id"] == fragment }
      abort "#{current.path}: missing anchor #{href}"
    end
  end
end

def guide_files
  Dir["**/*"].grep(/\.(?:md|markdown|mkd|mkdn|mkdown)$/i).reject { |path| path.match?(%r{(?:\A|/)_}) }
end

def verify(destination)
  abort "Missing index.md" unless File.file?("index.md")
  routes = check_metadata(guide_files)
  site = Jekyll::Site.new(Jekyll.configuration("destination" => destination, "strict_front_matter" => true))
  site.process

  root = Addressable::URI.parse("#{site.config.fetch('url')}#{site.config.fetch('baseurl')}/").normalize
  output = Dir.chdir(destination) do
    Dir.glob("**/*").select { |path| File.file?(path) }.to_h { |path| [path, File.absolute_path(path)] }
  end
  routes.each do |route, file|
    path = output[route.delete_prefix("/") + "index.html"]
    abort "#{file}: missing rendered page at #{route}" unless path
    doc = Nokogiri::HTML(File.read(path))
    check_content(file, doc, root.host)
    check_links(doc, root.join(route.delete_prefix("/")), root, output)
  end
  puts "Verified #{routes.size} pages and their internal links"
end

Dir.mktmpdir { |dir| verify(dir) } if __FILE__ == $PROGRAM_NAME
