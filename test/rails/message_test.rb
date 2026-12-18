require "rails/test_helper"

# A text filter for the tests. Radiant names a filter from its class with
# String#to_name, from its string_extensions plugin, which Radiant 8 doesn't
# load yet (so any text filter fails to load), so the test loads it.
require Rails.root.join("lib/plugins/string_extensions/lib/string_extensions").to_s
class ShoutFilter < ::TextFilter
  def filter(text) = text.upcase
end

module RadiantReader
  class MessageTest < ActiveSupport::TestCase
    def new_message(subject = "Hello", **attrs) = Message.create!(subject:, body: "<p>Hi <r:recipient:name /></p>", **attrs)

    def reader(name, **attrs)
      Reader.create!(name:, email: "#{name.parameterize}@example.com", password: "secret", **attrs)
    end

    test "needs a subject and body" do
      m = Message.new
      refute m.valid?
      assert_equal %i[subject body], m.errors.details.keys
    end

    test "starts as a draft and can be published" do
      m = new_message
      assert_equal 1, m.status_id
      assert_equal "Draft", m.status.name
      refute m.published?
      m.published!
      assert m.reload.published?
      assert_equal [m], Message.published.to_a
      m.status = Status[:hidden]
      m.save!
      assert_equal [m], Message.published.to_a, "Hidden counts as published in the lists, as before"
    end

    test "functions" do
      welcome = new_message("Welcome", function_id: "welcome")
      plain = new_message("News")
      assert_equal "welcome", welcome.function.to_s
      assert welcome.administrative?
      refute plain.has_function?
      assert_equal [welcome], Message.administrative.to_a
      assert_equal [plain], Message.ordinary.to_a
      blank = new_message("From the old form", function_id: "")
      assert_equal [blank, plain], Message.ordinary.to_a, "the old admin form saved no function as an empty string"
      assert_equal [welcome], Message.administrative.to_a
      assert_equal [welcome], Message.for_function(:welcome).to_a
      assert_nil MessageFunction["unknown"]
      assert_equal MessageFunction["Welcome"], welcome.function
      assert_equal "group welcome", MessageFunction["group_welcome"].humanize
      assert_equal Messages::FUNCTIONS, MessageFunction.find_all.map(&:to_s)
    end

    test "the functional message: the group's own, or the one with no groups" do
      group = Group.create!(name: "Branch")
      other = Group.create!(name: "Other")
      site = new_message("Site welcome", function_id: "welcome")
      own = new_message("Branch welcome", function_id: "welcome")
      own.permit(group)

      assert_equal site, Message.functional(:welcome)
      assert_equal own, Message.functional(:welcome, group)
      assert_equal site, Message.functional(:welcome, other), "fixed: the old code failed here"
      assert_nil Message.functional(:invitation)
    end

    test "groups are stored as the old site stored them" do
      group = Group.create!(name: "Branch")
      m = new_message
      m.permit(group)
      m.permit(group)
      permission = Permission.last
      assert_equal "Message", permission.permitted_type
      assert_equal m, permission.permitted
      assert_equal 1, m.permissions.count
      assert_equal [group], m.groups.to_a
      assert_equal group, m.group
      assert m.has_group?(group)
      refute m.reader_visible?
      assert_equal [m], group.messages.to_a
      assert_equal [permission], group.message_permissions.to_a
      assert_equal [permission], Permission.for_messages.to_a
      assert_equal [permission], Permission.for(m).to_a
      assert_equal permission, group.permission_for(m)
      assert_equal [group], Group.attached_to([m]).to_a
      assert_equal group.id.to_s, m.group_id_list
    end

    test "an existing permission row for a message finds it" do
      group = Group.create!(name: "Branch")
      m = new_message
      Permission.create!(group_id: group.id, permitted_id: m.id, permitted_type: "Message")
      assert_equal [group], m.reload.groups.to_a
      assert_equal m, Permission.last.permitted
    end

    test "group scopes and visibility" do
      a = Group.create!(name: "A")
      b = Group.create!(name: "B")
      open = new_message("Open")
      for_a = new_message("For A")
      for_a.permit(a)
      for_b = new_message("For B")
      for_b.permit(b)
      ann = reader("Ann Smith")
      a.admit(ann)
      bob = reader("Bob Jones")

      assert_equal [open], Message.ungrouped.to_a
      assert_equal [for_a, for_b].sort_by(&:id), Message.grouped.to_a.sort_by(&:id)
      assert_equal [for_a], Message.belonging_to(a).to_a
      assert_equal [open, for_a].sort_by(&:id), Message.visible_to(ann.reload).to_a.sort_by(&:id)
      assert_equal [open], Message.visible_to(bob).to_a
      assert_equal [open], Message.visible_to(nil).to_a
      assert_equal [for_a], Message.find_these([for_a.id]).to_a

      assert open.visible_to?(nil)
      refute for_a.visible_to?(nil)
      assert for_a.visible_to?(ann)
      refute for_a.visible_to?(bob)
      admin = ::User.create!(name: "Admin", login: "admin", password: "radiant", admin: true)
      assert for_a.visible_to?(Reader.for_user(admin)), "admins see every message, as before"

      for_a.group_id_list = "#{a.id}, #{b.id}"
      assert_equal [a, b], for_a.groups.to_a
      assert_nil for_a.group
    end

    test "readers and deliveries" do
      a = Group.create!(name: "A")
      ann = reader("Ann Smith", activated_at: Time.current)
      bob = reader("Bob Jones")
      cy = reader("Cy Ode")
      a.admit(ann)
      a.admit(bob)
      open = new_message("Open")
      for_a = new_message("For A")
      for_a.permit(a)

      assert_equal [ann, bob, cy], open.possible_readers.to_a
      assert_equal [ann, bob], for_a.possible_readers.to_a
      assert_equal [ann], for_a.active_readers.to_a
      assert_equal [bob], for_a.inactive_readers.to_a
      refute for_a.delivered?
      assert_equal [ann, bob], for_a.undelivered_readers.to_a

      for_a.record_delivery(ann)
      for_a.record_delivery(ann)
      assert_equal 1, for_a.message_readers.count
      assert for_a.delivered?
      assert for_a.delivered_to?(ann)
      refute for_a.delivered_to?(bob)
      assert_equal [bob], for_a.undelivered_readers.to_a
      assert_equal for_a.message_readers.first, for_a.delivery_to(ann)
      assert_nil for_a.delivery_to(bob)
      assert_equal [for_a], ann.messages.to_a
    end

    test "a message object kept in memory sees deliveries made since it was loaded" do
      m = new_message
      ann = reader("Ann Smith")
      refute m.delivered?
      travel 1.minute
      MessageReader.create!(message_id: m.id, reader: ann, sent_at: Time.current)
      assert m.delivered?
      assert_equal [ann], m.recipients.to_a
    end

    test "a delivery counts once its time has come, not from when the server started" do
      m = new_message
      ann = reader("Ann Smith")
      travel_to(1.hour.ago) { MessageReader.create!(message: m, reader: ann, sent_at: 30.minutes.from_now) }
      assert_equal [ann], m.recipients.to_a
      later = reader("Bob Jones")
      MessageReader.create!(message: m, reader: later, sent_at: 1.hour.from_now)
      assert_equal [ann], m.recipients.to_a
      assert_equal 1, MessageReader.undelivered.count
      assert_equal 1, MessageReader.delivered.count
      assert_equal [m.message_readers.find_by(reader: ann)], MessageReader.to_reader(ann).to_a
    end

    test "deliveries keep their groups as YAML" do
      m = new_message
      delivery = m.reader_message_deliveries.create!(target_group_ids: [3, 5])
      assert_equal [3, 5], delivery.reload.target_group_ids
      raw = ActiveRecord::Base.connection.select_value("SELECT target_group_ids FROM reader_message_deliveries WHERE id = #{delivery.id}")
      assert_equal "---\n- 3\n- 5\n", raw
      ActiveRecord::Base.connection.execute("UPDATE reader_message_deliveries SET target_group_ids = '--- \n- 7\n' WHERE id = #{delivery.id}")
      assert_equal [7], delivery.reload.target_group_ids, "reads what the old site's YAML wrote"
    end

    test "filters the body with its text filter" do
      plain = new_message
      assert_equal plain.body, plain.filtered_body
      shouted = new_message(filter_id: "Shout")
      assert_equal plain.body.upcase, shouted.filtered_body
    end

    test "stamps and order" do
      u = ::User.create!(name: "Admin", login: "admin", password: "radiant")
      UserActionObserver.current_user = u
      older = travel_to(1.day.ago) { new_message("Older") }
      newer = new_message("Newer")
      assert_equal u, newer.created_by
      assert_equal [newer, older], Message.all.to_a
    ensure
      UserActionObserver.current_user = nil
    end
  end
end
