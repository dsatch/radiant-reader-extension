module RadiantReader
  # A page rendered from a Rails view (the layouts gem's RailsPage) is
  # never cached, as before (the old lib/grouped_rails_page.rb): it shows
  # what a controller gave it, such as a reader's own account.
  module GroupedRailsPage
    def cache? = false
  end
end
