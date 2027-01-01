module RadiantReader
  # The site's groups, in their tree, for the page editor's "Add from the site"
  # forms to choose from, if the CKEditor extension is installed.
  module EditorForms
    def self.add(editor = defined?(::RadiantCkEditorFilter) && ::RadiantCkEditorFilter)
      return unless editor.respond_to?(:form)

      editor.list("groups") { branch(Group.arrange) }
      tags(editor) if editor.respond_to?(:tag)
    end

    # What its tags do, for the outline of tags inside tags. The words are under
    # site_tags.
    def self.tags(editor)
      editor.tag "group", job: :go, to: :group, fields: { id: { type: :menu, list: "groups", instead: %w[name] } }
      editor.tag "group:homepage", job: :go, in: :group, to: :page, write: "homepage"
      editor.tag "group:subgroups:each", job: :each, in: :group, to: :group, write: "subgroups:each"
      %w[name description url].each { editor.tag "group:#{_1}", job: :show, in: :group, write: _1 }
      editor.tag "reader", job: :go, to: :person, offer: false
      %w[name forename surname phone mobile email postal_address organisation].each do |detail|
        editor.tag "reader:#{detail}", job: :show, in: :person, write: detail
      end
      editor.tag "reader:if_organisation", job: :if, in: :person, write: "if_organisation", opposite: true
    end

    def self.branch(tree, depth = 0)
      tree.flat_map { |group, children| [[group.id, group.name, depth], *branch(children, depth + 1)] }
    end
  end
end
