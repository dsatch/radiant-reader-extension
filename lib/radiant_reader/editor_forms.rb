module RadiantReader
  # The site's groups, in their tree, for the page editor's "Add from the site"
  # forms to choose from, if the CKEditor extension is installed.
  module EditorForms
    def self.add(editor = defined?(::RadiantCkEditorFilter) && ::RadiantCkEditorFilter)
      return unless editor.respond_to?(:form)

      editor.list("groups") { branch(Group.arrange) }
    end

    def self.branch(tree, depth = 0)
      tree.flat_map { |group, children| [[group.id, group.name, depth], *branch(children, depth + 1)] }
    end
  end
end
