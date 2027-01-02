require "rails/test_helper"
require "minitest/mock"

# A text filter for the tests: wraps the text, leaving its tags alone.
class WrapFilter < ::TextFilter
  def filter(text) = "<div class=\"wrapped\">#{text}</div>"
end

module RadiantReader
  class SendingTest < ActiveSupport::TestCase
    setup do
      ActionMailer::Base.deliveries.clear
      @admin = ::User.create!(name: "Office Admin", login: "office", email: "office@example.com", password: "radiant")
      UserActionObserver.current_user = @admin
      { "email.name" => nil, "email.address" => nil, "email.prefix" => nil, "email.layout" => nil,
        "site.name" => "Tree Growers", "site.host" => "trees.example.com" }.each { |k, v| Radiant::Config[k] = v }
    end

    teardown { UserActionObserver.current_user = nil }

    def reader(name, **attrs) = Reader.create!(name:, email: "#{name.parameterize}@example.com", password: "secret", **attrs)

    def new_message(body = "<p>Dear <r:recipient:name />,</p>", subject: "News", **attrs)
      Message.create!(subject:, body:, **attrs)
    end

    def html(mail) = mail.body.to_s

    test "the email fills in the message's tags inside the email layout" do
      ::Layout.create!(name: "email", content: "<html><title><r:title /></title><body><r:content /></body></html>")
      ann = reader("Ann Smith")
      m = new_message("<p>Dear <r:recipient:name />, from <r:sender:name /> (<r:sender:address />) at <r:site:name />, <r:site:url /></p>")

      mail = m.preview(ann)
      assert_equal "<html><title>News</title><body><p>Dear Ann Smith, from Office Admin (office@example.com) at Tree Growers, trees.example.com</p></body></html>", html(mail)
      assert_equal ["ann-smith@example.com"], mail.to
      assert_equal "Office Admin <office@example.com>", mail[:from].value
      assert_equal ["office@example.com"], mail.reply_to
      assert_equal "News", mail.subject
      assert_match %r{text/html}, mail.content_type
      assert_empty ActionMailer::Base.deliveries, "a preview isn't sent"
    end

    test "the settings name the sender, prefix the subject and choose the layout" do
      ::Layout.create!(name: "email", content: "default <r:content />")
      ::Layout.create!(name: "newsletter", content: "newsletter <r:content />")
      Radiant::Config["email.name"] = "Tree Growers Office"
      Radiant::Config["email.address"] = "hello@example.com"
      Radiant::Config["email.prefix"] = "[TG] "
      Radiant::Config["email.layout"] = "newsletter"
      ann = reader("Ann Smith")

      mail = new_message("hi").preview(ann)
      assert_equal "Tree Growers Office <hello@example.com>", mail[:from].value
      assert_equal ["hello@example.com"], mail.reply_to
      assert_equal "[TG] News", mail.subject
      assert_equal "newsletter hi", html(mail)

      own = ::Layout.create!(name: "special", content: "special <r:content />")
      assert_equal "special hi", html(new_message("hi", layout_id: own.id).preview(ann)), "the message's own layout wins"

      ::Layout.find_by!(name: "newsletter").destroy # chosen, then deleted
      assert_equal "hi", html(new_message("hi").preview(ann)), "with no such layout, just the message"
    end

    test "the email page keeps one part per name" do
      page = MessagePage.new
      page.build_parts_from_hash!(body: "first", extra: "x")
      page.build_parts_from_hash!(body: "second")
      assert_equal [%w[body second], %w[extra x]], page.parts.map { [_1.name, _1.content] }
      assert_equal "", page.parts.first.filter_id
      assert_same page, page.find_by_path("/anything")
      assert_nil page.homegroup
    end

    test "the text filter runs before the tags are filled in" do
      ann = reader("Ann Smith")
      assert_equal %(<div class="wrapped">Hi Ann Smith</div>), html(new_message("Hi <r:recipient:name />", filter_id: "Wrap").preview(ann))
    end

    test "what readers typed is escaped" do
      eve = reader("Eve <script>x</script>")
      assert_equal "Eve &lt;script&gt;x&lt;/script&gt;", html(new_message("<r:recipient:name />").preview(eve))
    end

    test "a message's group fills in r:group" do
      group = Group.create!(name: "Waikato")
      ann = reader("Ann Smith")
      m = new_message("<r:group:name /> news")
      m.permit(group)
      assert_equal "Waikato news", html(m.reload.preview(ann))
    end

    test "links to the account pages are the reader's routes" do
      ann = reader("Ann Smith")
      m = new_message("<r:recipient:activation_url /> <r:recipient:repassword_url /> <r:site:login_url />")
      ann.reload
      assert_match %r{\Ahttps?://[^/]+/account/activate/#{ann.id}/\S+ https?://[^/]+/account/repassword/#{ann.id}/\S+ https?://[^/]+/account/login\z},
                   html(m.preview(ann))
    end

    test "deliver sends to each reader, records it and publishes the message" do
      ann = reader("Ann Smith")
      bob = reader("Bob Jones")
      m = new_message
      assert_equal [], m.deliver(Reader.all)
      assert_equal %w[ann-smith@example.com bob-jones@example.com], ActionMailer::Base.deliveries.flat_map(&:to)
      assert_includes ActionMailer::Base.deliveries.first.body.to_s, "Dear Ann Smith"
      assert m.reload.published?
      assert m.delivered_to?(ann)
      assert m.delivered_to?(bob)
      assert_equal [ann, bob], m.recipients.to_a
    end

    test "deliver gives the readers it failed for, and publishes unless all failed" do
      ann = reader("Ann Smith")
      bob = reader("Bob Jones")
      m = new_message
      real = ReaderNotifier.method(:reader_message)
      failing_for_bob = ->(r, *rest) { r == bob ? raise("no mail server") : real.call(r, *rest) }
      ReaderNotifier.stub(:reader_message, failing_for_bob) do
        assert_equal [bob], m.deliver([ann, bob])
      end
      assert m.reload.published?
      assert m.delivered_to?(ann)
      refute m.delivered_to?(bob)

      other = new_message("x")
      ReaderNotifier.stub(:reader_message, ->(*) { raise "no mail server" }) do
        assert_equal [ann, bob], other.deliver([ann, bob])
      end
      refute other.reload.published?, "nothing was sent"
      refute new_message("y").tap { _1.deliver([]) }.reload.published?, "sending to no one counts as all failed"
    end

    test "a preview goes to the first possible reader, or a reader for the admin" do
      m = new_message
      mail = m.preview
      assert_equal ["office@example.com"], mail.to
      assert_equal @admin, Reader.find_by(user_id: @admin.id).user, "made for the admin, as before"
      cy = reader("Aaron Cy")
      assert_equal ["aaron-cy@example.com"], new_message.preview.to
      assert cy
    end

    test "functional messages: the group's own, or the site's" do
      group = Group.create!(name: "Waikato")
      ann = reader("Ann Smith")
      new_message("site invitation", subject: "Invitation", function_id: "invitation")
      own = new_message("group invitation", subject: "Waikato invitation", function_id: "group_invitation")
      own.permit(group)
      site_group_invitation = new_message("site group invitation", subject: "Group invitation", function_id: "group_invitation")

      token = ann.perishable_token
      assert ann.send_invitation_message
      refute_equal token, ann.reload.perishable_token, "the emailed link's token is renewed"
      assert ann.send_group_invitation_message(group)
      assert ann.send_group_invitation_message(Group.create!(name: "Other"))
      assert_equal ["Invitation", "Waikato invitation", "Group invitation"], ActionMailer::Base.deliveries.map(&:subject)
      assert site_group_invitation.delivered_to?(ann)

      error = assert_raises(StandardError) { ann.send_password_reset_message }
      assert_equal "No password_reset message could be found", error.message
    end

    test "activating sends the welcome and each group's own welcome" do
      waikato = Group.create!(name: "Waikato")
      plain = Group.create!(name: "Plain")
      ann = reader("Ann Smith")
      waikato.admit(ann)
      plain.admit(ann)
      new_message("Welcome <r:recipient:name />", subject: "Welcome", function_id: "welcome")
      group_welcome = new_message("Welcome to <r:group:name />", subject: "Waikato welcome", function_id: "group_welcome")
      group_welcome.permit(waikato)
      new_message("site group welcome", subject: "Site group welcome", function_id: "group_welcome")

      refute ann.activated?
      plain.send_welcome_to(ann)
      waikato.send_welcome_to(ann)
      assert_empty ActionMailer::Base.deliveries, "no welcome until activated"

      ann.reload.activate!
      assert ann.activated?
      assert ann.newly_activated?
      assert_equal ["Welcome", "Waikato welcome"], ActionMailer::Base.deliveries.map(&:subject)
      assert_equal "Welcome to Waikato", ActionMailer::Base.deliveries.last.body.to_s
    end

    test "activating with no welcome message sends none, and the groups' welcomes still go" do
      ann = reader("Ann Smith")
      waikato = Group.create!(name: "Waikato")
      waikato.admit(ann)
      new_message("Hi", subject: "Waikato welcome", function_id: "group_welcome").permit(waikato)
      token = ann.reload.perishable_token
      ann.activate!
      assert ann.reload.activated?
      refute_equal token, ann.perishable_token, "the emailed link still works only once"
      assert_equal ["Waikato welcome"], ActionMailer::Base.deliveries.map(&:subject)
    end

    test "the reader's tags are on Radiant's pages" do
      ann = reader("Ann Smith")
      page = ::Page.new(title: "Members", slug: "members", breadcrumb: "Members")
      page.parts.build(name: "body", content: %(<r:reader id="#{ann.id}"><r:name /> <r:email /></r:reader>))
      assert_equal "Ann Smith ann-smith@example.com", page.render
      assert_includes ::Page.new.tags, "recipient:name"
      assert_includes ::Page.new.tags, "truncate", "deprecated names too"

      Radiant::Config["site.title"] = "Tree Growers' site"
      page.parts.first.content = "<r:site:title /> at <r:site><r:host /></r:site>"
      assert_equal "Tree Growers' site at trees.example.com", page.render, "Radiant's own r:site, outside email"

      page.parts.first.content = "<r:site:name />"
      error = assert_raises(Tags::TagError) { page.render }
      assert_match "only works in email", error.message, "the reader's site tags stay email-only"

      page.parts.first.content = %(<r:readers:each by="name"><r:reader:name />;</r:readers:each>)
      assert_equal Reader.order(:name).map { "#{_1.name};" }.join, page.render, "reader lists work outside a request too"
    end
  end
end
