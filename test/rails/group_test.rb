require "rails/test_helper"

module RadiantReader
  class GroupTest < ActiveSupport::TestCase
    def group(name, **attrs) = Group.create!(name:, **attrs)

    def page(slug)
      layout = Layout.first || Layout.create!(name: "Main", content: "<r:content />")
      Page.create!(title: slug, slug:, breadcrumb: slug, status_id: Status[:published].id, layout:,
                   parent: Page.find_by(parent_id: nil))
    end

    setup do
      Page.create!(title: "Home", slug: "/", breadcrumb: "Home", status_id: Status[:published].id)
    end

    test "makes a slug from the name, as the old model did" do
      assert_equal "tree-farmers", group("Tree Farmers").slug
      assert_equal "kept", group("Named", slug: "kept").slug
    end

    test "needs a name, and a name and slug no other group has" do
      group("Farmers")
      assert_includes Group.new.tap(&:valid?).errors.details[:name], { error: :blank }
      assert_includes Group.new(name: "Farmers").tap(&:valid?).errors.details[:name], { error: :taken }
      assert_includes Group.new(name: "Other", slug: "farmers").tap(&:valid?).errors.details[:slug], { error: :taken }
    end

    test "lists groups by position" do
      c = group("C", position: 3)
      a = group("A", position: 1)
      b = group("B", position: 2)
      assert_equal [a, b, c], Group.all.to_a
    end

    test "keeps the tree in the ancestry column" do
      root = group("Root")
      child = group("Child", parent: root)
      grandchild = group("Grandchild", parent_id: child.id)

      assert_equal root.id.to_s, child.ancestry
      assert_equal "#{root.id}/#{child.id}", grandchild.ancestry
      assert_equal child, grandchild.parent
      assert_equal root, grandchild.root
      assert_equal 2, grandchild.depth
      assert root.root?
      refute child.root?
      assert_equal [child], root.children.to_a
      assert_equal [child, grandchild].sort_by(&:id), root.descendants.to_a.sort_by(&:id)
      assert_equal [root, child].sort_by(&:id), grandchild.ancestors.to_a.sort_by(&:id)
      assert_equal [root, child, grandchild].sort_by(&:id), grandchild.path.to_a.sort_by(&:id)
      assert_equal [root, child, grandchild].sort_by(&:id), root.subtree.to_a.sort_by(&:id)
    end

    test "moving a group moves the groups below it" do
      a = group("A")
      b = group("B")
      child = group("Child", parent: a)
      grandchild = group("Grandchild", parent: child)

      child.update!(parent: b)
      assert_equal "#{b.id}/#{child.id}", grandchild.reload.ancestry
      assert_equal [child], b.children.to_a

      child.update!(parent: nil)
      assert_nil child.reload.ancestry
      assert_equal child.id.to_s, grandchild.reload.ancestry
    end

    test "can't go under itself or a group below it" do
      a = group("A")
      child = group("Child", parent: a)
      a.parent = child
      refute a.valid?
      assert_includes a.errors[:base], "Group cannot be a descendant of itself."
    end

    test "deleting a group deletes the groups below it and their permissions" do
      root = group("Root")
      child = group("Child", parent: root)
      grandchild = group("Grandchild", parent: child)
      grandchild.permissions.create!(permitted: page("news"))
      other = group("Other")

      root.destroy
      assert_equal [other], Group.all.to_a
      assert_equal 0, Permission.count
    end

    test "arrange nests the groups" do
      root = group("Root")
      child = group("Child", parent: root)
      other = group("Other")
      assert_equal({ root => { child => {} }, other => {} }, Group.arrange)
    end

    test "scopes" do
      open = group("Open", public: true)
      closed = group("Closed", public: false)
      home = page("members")
      with_home = group("Home", homepage: home)

      assert_equal [open], Group.subscribable.to_a
      assert_equal [closed], Group.unsubscribable.to_a
      assert_equal [with_home], Group.with_home_page.to_a
      assert_equal [open, closed].sort_by(&:id), Group.find_these([open.id, closed.id]).to_a.sort_by(&:id)
      assert_equal [], Group.find_these([]).to_a
      assert_equal [with_home], Group.except_groups([open, closed.id]).to_a
      assert_equal "/members/", with_home.url
      assert_nil open.url
    end

    test "containing finds a reader's groups, once each" do
      a = group("A")
      b = group("B")
      reader = Struct.new(:id).new(7)
      a.memberships.create!(reader_id: 7)
      a.memberships.create!(reader_id: 7) # admitted twice
      b.memberships.create!(reader_id: 8)
      assert_equal [a], Group.containing(reader).to_a
      assert_equal a.memberships.first, a.membership_for(reader)
    end

    test "attached_to finds the groups holding any of the records" do
      news = page("news")
      about = page("about")
      a = group("A")
      b = group("B")
      group("C")
      a.permissions.create!(permitted: news)
      b.permissions.create!(permitted: about)

      assert_equal [a], Group.attached_to([news]).to_a
      assert_equal [a, b], Group.attached_to([news, about]).to_a
      assert_equal [], Group.attached_to([]).to_a
      assert_equal a.permissions.first, a.permission_for(news)
      assert_nil b.permission_for(news)
    end

    test "permissions keep the record's class name and find it again" do
      news = page("news")
      a = group("A")
      permission = a.permissions.create!(permitted: news)
      assert_equal "Page", permission.permitted_type
      assert_equal news, permission.permitted
      assert_equal [permission], Permission.for(news).to_a
      assert_equal [permission], Permission.to_groups([a.id]).to_a
      assert_equal [a.memberships.create!(reader_id: 3)], Membership.of(a).to_a
    end
  end
end
