module RadiantReader
  # The tags and attributes a reader's description may keep, from the old
  # extension's lib/sanitize/config/generous.rb, written for the sanitize
  # gem by Ryan Grove (MIT licensed, copyright (c) 2011 Ryan Grove).
  GENEROUS = {
    elements: %w[
      a b blockquote br caption cite code dd del dl dt em h1 h2 h3 h4 h5 h6 i img li ol p pre small span strike
      strong sub sup table tbody td th thead tr u ul
    ],
    attributes: {
      all: %w[dir lang title class],
      "a" => ["href"],
      "blockquote" => ["cite"],
      "img" => %w[align alt height src width],
      "ol" => %w[start reversed type],
      "ul" => ["type"],
      "th" => %w[colspan rowspan],
      "td" => %w[colspan rowspan]
    },
    protocols: {
      "a" => { "href" => ["ftp", "http", "https", "mailto", :relative] },
      "blockquote" => { "cite" => ["http", "https", :relative] },
      "del" => { "cite" => ["http", "https", :relative] },
      "img" => { "src" => ["http", "https", :relative] }
    }
  }.freeze
end
