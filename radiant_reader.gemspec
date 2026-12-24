require_relative "lib/radiant_reader/version"

Gem::Specification.new do |spec|
  spec.name        = "radiant_reader"
  spec.version     = RadiantReader::VERSION
  spec.authors     = [ "William Ross", "Benny Degezelle", "Craig Ambrose", "Dean Satchell" ]
  spec.homepage    = "https://github.com/dsatch/radiant-reader-extension"
  spec.summary     = "Site visitor accounts, groups and messages for Radiant CMS."
  spec.description = "The Radiant reader extension, on its way to Rails 8."
  spec.license     = "MIT"

  spec.required_ruby_version = ">= 3.3"

  spec.metadata["homepage_uri"]    = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage

  spec.add_dependency "bcrypt", "~> 3.1"
  spec.add_dependency "radiant_layouts", ">= 2.0.0.pre"
  spec.add_dependency "csv"
  spec.add_dependency "stringex", "~> 2.8"
  # stringex requires ostruct, which Ruby 4.0 no longer includes, without declaring it.
  spec.add_dependency "ostruct"
  spec.add_dependency "sanitize", "~> 7.0"
  # Resizes readers' photos and strips their EXIF, with libvips, which must
  # be installed on the server (brew install vips, apt install libvips42).
  spec.add_dependency "image_processing", "~> 1.14"

  spec.files = Dir.chdir(File.expand_path(__dir__)) do
    Dir["{app,config,db}/**/*", "lib/radiant_reader.rb", "lib/radiant_reader/**/*", "LICENSE", "README.md"]
  end
end
