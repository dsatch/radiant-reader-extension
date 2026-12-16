require "test_helper"

class VersionTest < Minitest::Test
  def test_the_gem_loads
    assert_match(/\A4\.0\.0/, RadiantReader::VERSION)
  end
end
