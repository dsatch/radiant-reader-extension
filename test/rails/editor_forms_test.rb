require "rails/test_helper"

# What this adds to the page editor's "Add from the site" menu.
class EditorFormsTest < ActiveSupport::TestCase
  # Stands in for the CKEditor extension, which isn't loaded with its forms here.
  class Editor
    attr_reader :forms, :lists, :tags

    def initialize = (@forms, @lists, @tags = {}, {}, {})
    def form(name, **given) = @forms[name] = given
    def list(name, &block) = @lists[name] = block
    def tag(name, **given) = @tags[name] = given
  end

  def editor = @editor ||= Editor.new.tap { RadiantReader::EditorForms.add(_1) }

  test "the groups come in their tree" do
    top = RadiantReader::Group.create!(name: "Branches", position: 1)
    below = RadiantReader::Group.create!(name: "North", parent_id: top.id)
    last = RadiantReader::Group.create!(name: "Seniors", position: 2)
    assert_equal [[top.id, "Branches", 0], [below.id, "North", 1], [last.id, "Seniors", 0]], editor.lists["groups"].call
  end

  test "nothing happens without an editor that takes forms" do
    assert_nil RadiantReader::EditorForms.add(nil)
    assert_nil RadiantReader::EditorForms.add(Module.new)
  end

  test "its tags are worded for the outline, and the site has them" do
    names = Page.new.tags.map(&:to_s)
    assert editor.tags.any?
    editor.tags.each do |name, given|
      assert names.any? { _1.match?(/\A#{name.gsub(/%\{\w+\}/, "[^:]+")}\z/) }, name
      words = I18n.t(given[:words] || "site_tags.#{name.tr(":", "_")}")
      assert words.is_a?(Hash) && words.values_at(:name, :said).all?(String), name
      assert words[:said_not], name if given[:opposite]
      assert_equal given.fetch(:fields, {}).keys.sort, words.fetch(:fields, {}).keys.sort, name
    end
  end
end
