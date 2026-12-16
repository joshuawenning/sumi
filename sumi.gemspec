require_relative "lib/sumi/version"

Gem::Specification.new do |spec|
  spec.name = "sumi"
  spec.version = Sumi::VERSION
  spec.authors = ["Joshua Wenning"]
  spec.email = ["joshuawenning@gmail.com"]
  spec.summary = "A flat-file site framework for Ruby."
  spec.description = "Sumi reads a directory of content, YAML blueprints, and HTML+ERB templates, and serves the site and an editorial panel as a Rack application."
  spec.homepage = "https://github.com/joshuawenning/sumi"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2"

  spec.files = Dir["lib/**/*", "LICENSE", "README.md"]
  spec.require_paths = ["lib"]
  spec.metadata = {
    "homepage_uri" => spec.homepage,
    "source_code_uri" => spec.homepage,
    "rubygems_mfa_required" => "true"
  }

  spec.add_dependency "herb", "~> 0.11"
  spec.add_dependency "kramdown", "~> 2.4"
  spec.add_dependency "kramdown-parser-gfm", "~> 1.1"
  spec.add_dependency "rack", ">= 3"
end
