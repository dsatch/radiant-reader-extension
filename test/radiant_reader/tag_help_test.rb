require "test_helper"

# The tags' help, shown under Available Tags.
class TagHelpTest < Minitest::Test
  HELP = RadiantReader::TagHelp::ALL
  TAGS = RadiantReader::Tags

  def test_every_tag_but_the_deprecated_ones_has_help
    assert_equal TAGS::DEFINITIONS.keys.sort, HELP.keys.sort
  end

  # A tag in an example may be joined to the ones around it.
  def test_examples_use_tags_there_are
    radiant = %w[content find link pagination children:each]
    known = TAGS.names + radiant
    HELP.each do |name, help|
      help.scan(/<r:([a-z0-9_:]+)/).flatten.each do |used|
        assert known.any? { _1 == used || _1.end_with?(":#{used}") }, "#{name}: r:#{used}"
      end
      refute_match(/^ /, help[/\A.*?(?=<pre>)/m], "#{name}: text stays unindented")
    end
  end
end
