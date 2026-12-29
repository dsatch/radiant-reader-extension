require "rails/test_helper"
require "minitest/mock"

module RadiantReader
  class ReaderTest < ActiveSupport::TestCase
    def reader(name = "Ann Smith", **attrs)
      Reader.create!(name:, email: "#{name.parameterize}@example.com", password: "secret", password_confirmation: "secret", **attrs)
    end

    def user(name = "Admin Person", **attrs)
      ::User.create!(name:, login: name.parameterize, email: "#{name.parameterize}@example.org", password: "radiant", **attrs)
    end

    def with_config(settings, &)
      ::Radiant::Config.stub(:[], ->(key) { settings[key] }, &)
    end

    test "fills the name parts from each other" do
      r = reader("Ann Mary Smith")
      assert_equal ["Ann Mary Smith", "Ann", "Smith"], [r.name, r.forename, r.surname]
      r.update!(forename: "Anna")
      assert_equal "Anna Smith", r.name
      r = Reader.create!(forename: "Bo", surname: "Li", email: "bo@example.com", password: "secret")
      assert_equal "Bo Li", r.name
    end

    test "the old checks" do
      reader("Ann Smith", nickname: "ann")
      user("Office", email: "office@example.org")
      details = ->(attrs) { Reader.new({ name: "Cy Ode", email: "cy@example.com", password: "secret" }.merge(attrs)).tap(&:valid?).errors.details }

      assert_includes details.({ email: "" })[:email], { error: :blank }
      assert_includes details.({ email: "nope" })[:email], { error: :invalid }
      assert_includes details.({ email: "ann-smith@example.com" })[:email], { error: :taken }
      assert_includes details.({ email: "office@example.org" })[:email], { error: :taken_by_author }
      assert_includes details.({ nickname: "ann" })[:nickname], { error: :taken }
      assert_includes details.({ password: "abc" })[:password], { error: :too_short, count: 5 }
      assert_includes details.({ password_confirmation: "other" })[:password], { error: :confirmation }
      assert_includes details.({ password: "x" * 73 })[:password], { error: :too_long, count: 72 }
      assert_includes details.({ password: nil })[:password], { error: :too_short, count: 5 }
      assert_empty details.({})
    end

    test "an existing reader keeps their password unless it changes" do
      r = reader
      r = Reader.find(r.id)
      r.name = "Ann Jones"
      assert r.valid?
      r.password = ""
      assert r.valid?, "a blank password changes nothing, as with authlogic"
      refute r.password_changed?
    end

    test "new passwords use bcrypt" do
      r = reader
      assert Passwords.bcrypt?(r.crypted_password)
      assert_nil r.password_salt
      r = Reader.find(r.id)
      assert r.valid_password?("secret")
      refute r.valid_password?("Secret")
      refute r.valid_password?("")
    end

    test "an old authlogic password works once and becomes bcrypt" do
      r = reader
      r.update_columns(crypted_password: Passwords.sha512("oldpass", "salty"), password_salt: "salty")
      r = Reader.find(r.id)
      refute r.valid_password?("wrong")
      assert_equal "salty", r.reload.password_salt
      assert r.valid_password?("oldpass")
      r.reload
      assert Passwords.bcrypt?(r.crypted_password)
      assert_nil r.password_salt
      assert r.valid_password?("oldpass")
    end

    test "a password copied from a Radiant 1 admin user works and becomes bcrypt" do
      r = reader
      r.update_columns(crypted_password: Digest::SHA1.hexdigest("--pepper--radiant--"), password_salt: "pepper")
      r = Reader.find(r.id)
      assert r.valid_password?("radiant")
      assert Passwords.bcrypt?(r.reload.crypted_password)
    end

    test "tokens" do
      r = reader
      assert_equal 128, r.persistence_token.length
      assert_equal 20, r.single_access_token.length
      before = r.persistence_token
      r.update!(password: "another", password_confirmation: "another")
      refute_equal before, r.persistence_token, "a new password signs out other sessions"

      r.update!(activated_at: Time.current)
      perishable = r.perishable_token
      r.update!(notes: "x")
      refute_equal perishable, r.perishable_token, "an active reader's perishable token changes on every save"

      r.update_columns(activated_at: nil)
      r = Reader.find(r.id)
      perishable = r.perishable_token
      r.update!(notes: "y")
      assert_equal perishable, r.perishable_token, "but not an inactive reader's, so the activation link keeps working"
      r.reset_perishable_token!
      refute_equal perishable, r.reload.perishable_token
    end

    test "create_password! makes a random password kept for the welcome message" do
      r = reader
      password = r.create_password!
      assert_equal 20, password.length
      assert_equal password, r.reload.clear_password
      assert r.valid_password?(password)
    end

    test "scopes" do
      ann = reader("Ann Smith", activated_at: Time.current, disabled: false)
      bob = reader("Bob Jones", disabled: true)
      cy = reader("Cy Ode")
      a = Group.create!(name: "A")
      b = Group.create!(name: "B")
      a.admit(ann)
      a.admit(ann)
      a.admit(bob)
      b.admit(bob)

      assert_equal [ann], Reader.active.to_a
      assert_equal [bob, cy], Reader.inactive.to_a
      assert_equal [bob], Reader.disabled.to_a
      assert_equal [ann], Reader.enabled.to_a
      assert_equal [ann, bob], Reader.in_any_group([a]).to_a
      assert_equal [bob], Reader.in_all_groups([a, b.id]).to_a
      assert_equal [ann, bob], Reader.also_in_group(a).to_a
      assert_equal [bob, cy], Reader.except_readers([ann]).to_a
      assert_equal [ann, bob], a.readers.to_a
      assert_equal [ann, bob], a.members.to_a
      assert_equal 3, a.memberships.count, "admitting twice makes a second membership, as before"
      assert_equal [ann, bob], a.memberships.by_reader_name.map(&:reader)
      assert_equal bob, Reader.find_by_nickname_or_email("bob-jones@example.com")
      with_config("reader.searchable_columns" => "name email") do
        assert_equal [bob], Reader.search("jones").to_a
      end
    end

    test "group membership" do
      r = reader
      a = Group.create!(name: "A")
      b = Group.create!(name: "B")
      refute r.is_grouped?
      a.admit(r)
      assert r.reload.is_grouped?
      assert r.has_group?(a)
      assert r.is_in?(a)
      refute r.has_group?(b)
      assert_equal a.memberships.first, r.membership_of(a)
      assert r.in_any_of_these_groups?([a, b])
      assert r.can_see?(Struct.new(:groups).new([]))
      assert r.can_see?(Struct.new(:groups).new([a]))
      refute r.can_see?(Struct.new(:groups).new([b]))
    end

    test "group ids come once each, in the groups' order, in a way MySQL allows" do
      last, first = [2, 1].map { |position| Group.create!(name: "Group #{position}").tap { _1.update_columns(position:) } }
      r = reader
      [last, first, first].each { |group| Membership.create!(reader: r, group:) }
      queries = []
      ids = ActiveSupport::Notifications.subscribed(->(*, sql) { queries << sql[:sql] }, "sql.active_record") { Reader.find(r.id).group_ids }
      assert_equal [first.id, last.id], ids
      # MySQL refuses SELECT DISTINCT when it's sorted by a column that isn't selected.
      refute queries.grep(/DISTINCT\W+groups\W+id\b.*ORDER BY/).any?, queries.join("\n")
    end

    test "directory" do
      ann = reader("Ann Smith")
      bob = reader("Bob Jones")
      cy = reader("Cy Ode")
      a = Group.create!(name: "A")
      a.admit(ann)
      a.admit(bob)

      with_config("reader.directory_visibility" => "public") do
        assert_equal [ann, bob, cy], Reader.visible_to(nil).to_a
        assert_equal [a], Group.visible_to(nil).to_a
      end
      with_config("reader.directory_visibility" => "private") do
        assert_equal [], Reader.visible_to(nil).to_a
        assert_equal [ann, bob, cy], Reader.visible_to(cy).to_a
      end
      with_config("reader.directory_visibility" => "grouped") do
        assert_equal [ann, bob], Reader.visible_to(ann).to_a
        assert_equal [], Reader.visible_to(cy).to_a
        assert cy.visible_to?(cy), "a reader always sees themself"
        refute cy.visible_to?(ann)
        assert bob.visible_to?(ann)
        assert_equal [a], Group.visible_to(ann).to_a
        assert_equal [], Group.visible_to(cy).to_a
        assert a.visible_to?(ann)
      end
      with_config({}) { assert_equal [], Reader.visible_to(ann).to_a }
    end

    test "names, addresses and home page" do
      r = reader("Ann Smith", nickname: "annie", post_line1: "1 Main St", post_city: "Wellington", post_country: "New Zealand")
      assert_equal "annie", r.preferred_name
      assert_equal "annie", r.preferred_informal_name
      assert_equal "ann_smith", r.filename
      assert r.postal_address?
      assert_includes r.postal_address.to_s, "Wellington"
      assert_nil r.home_url

      ::Page.create!(title: "Home", slug: "/", breadcrumb: "Home", status_id: Status[:published].id)
      home = ::Page.create!(title: "Members", slug: "members", breadcrumb: "Members", status_id: Status[:published].id,
                            parent: ::Page.find_by(parent_id: nil))
      Group.create!(name: "Members", homepage: home).admit(r)
      assert_equal home, r.reload.find_homepage
      assert_equal "/members/", r.home_url

      # The outer group's page first, and only one that's published.
      members = Group.find_by!(name: "Members")
      north = Group.create!(name: "North", parent: members, homepage: ::Page.find_by(parent_id: nil))
      north.admit(r)
      Group.where(id: [members.id, north.id]).update_all(position: 1)
      assert_equal home, r.reload.find_homepage
      home.update!(status_id: Status[:draft].id)
      assert_equal "/", r.reload.home_url
    end

    test "csv_for" do
      csv = Reader.csv_for([reader])
      assert_equal 2, csv.lines.size
      assert_includes csv.lines.last, "ann-smith@example.com"
    end

    test "for_user makes an activated reader sharing the user's details and password" do
      u = user("Admin Person", notes: "hi")
      r = Reader.for_user(u)
      assert r.persisted?
      assert_equal ["Admin Person", u.email, "hi", u.id], [r.name, r.email, r.notes, r.user_id]
      assert_equal u.password_digest, r.crypted_password
      assert r.activated?
      assert r.valid_password?("radiant")
      assert_equal r, Reader.for_user(u)
      assert r.is_user?
      refute r.is_admin?
      assert_equal r, u.reader
    end

    test "saving keeps the reader and the admin user in step" do
      u = user
      r = Reader.for_user(u)
      r = Reader.find(r.id)
      r.update!(email: "new@example.org", password: "changed", password_confirmation: "changed")
      u.reload
      assert_equal "new@example.org", u.email
      assert u.authenticate("changed")

      u.update!(name: "Admin Renamed", password: "fromuser")
      r.reload
      assert_equal "Admin Renamed", r.name
      assert r.valid_password?("fromuser")
    end

    test "stamps who created and updated a reader" do
      u = user
      UserActionObserver.current_user = u
      r = reader
      assert_equal u, r.created_by
      r.update!(notes: "x")
      assert_equal u, r.updated_by
    ensure
      UserActionObserver.current_user = nil
    end
  end
end
