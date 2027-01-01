require "rails/test_helper"

# What this adds to the page editor's "Add from the site" menu.
class EditorFormsTest < ActiveSupport::TestCase
  # Stands in for the CKEditor extension, which isn't loaded with its forms here.
  class Editor
    attr_reader :forms, :lists

    def initialize = (@forms, @lists = {}, {})
    def form(name, **given) = @forms[name] = given
    def list(name, &block) = @lists[name] = block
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
end
