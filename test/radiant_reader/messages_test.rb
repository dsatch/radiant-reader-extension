require "test_helper"
require "json"
require "open3"
require "rbconfig"

class MessagesTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  M = RadiantReader::Messages

  Rdr = Struct.new(:id, :activated_at, :group_ids, :email, keyword_init: true)
  Msg = Struct.new(:function_id, :group_ids, :updated_at, :created_at, :subject, :body, keyword_init: true)
  Delivery = Struct.new(:reader_id, :sent_at)

  NAMES = ["welcome", "Welcome", "GROUP_WELCOME", "", nil, "  ", "newsletter", "activation", :invitation].freeze
  STATUS_IDS = [nil, 1, 50, 90, 100, "100", 101, 102, "x"].freeze
  # Readers: id, activated?, groups. Reader 3 fails to send.
  READERS = [[1, true, [10]], [2, false, [10, 11]], [3, true, [11]], [4, false, []], [5, true, [12]]].freeze

  def readers = READERS.map { |id, act, g| Rdr.new(id:, activated_at: act ? Time.at(1) : nil, group_ids: g, email: "r#{id}@x.nz") }

  # Runs the old models, notifier and send action in a separate Ruby, with
  # ActiveRecord and ActionMailer stubbed, and prints what each gives.
  def old
    script = <<~'RUBY'
      require "json"
      root = ARGV[0]; input = JSON.parse(ARGV[1])
      class Object; def blank? = respond_to?(:empty?) ? empty? : !self; def present? = !blank?; end
      class String; def blank? = self !~ /\S/; end
      class NilClass; def blank? = true; end
      class Time
        alias_method :plain_to_s, :to_s
        def to_s(*format) = format.empty? ? plain_to_s : strftime("%Y-%m-%d %H:%M:%S")
      end
      module I18n; def self.t(key) = "T(#{key})"; end
      class Hash; def symbolize_keys = transform_keys(&:to_sym); end
      load File.join(root, "test/legacy/radiant/status.rb")
      load File.join(root, "legacy/app/models/message_function.rb")
      $declared = []
      module ActiveRecord; class Base
        def self.method_missing(name, *args, &b) = ($declared << [name.to_s, args.map(&:to_s)]; nil)
        def self.respond_to_missing?(name, *) = name != :has_site
        def self.named_scope(name, body = nil)
          (@scopes ||= {})[name] = body
          define_singleton_method(name) { |*a| body.respond_to?(:call) ? body.call(*a) : body }
        end
        attr_accessor :attrs
        def initialize(attrs = {}) = (@attrs = attrs)
        def method_missing(n, *a) = n.to_s.end_with?("=") ? @attrs[n.to_s.chomp("=")] = a.first : @attrs[n.to_s]
        def respond_to_missing?(*) = true
        def id = @attrs["id"]
      end; end
      class TextFilter; end; class UserActionObserver; end
      booted = Time.now
      load File.join(root, "legacy/app/models/message.rb")
      out = { "declared" => $declared.select { _1[0] == "has_many" || _1[0].start_with?("validates") } }
      out["functions"] = input["names"].map { |n| MessageFunction[n]&.name }
      out["administrative"] = input["names"].map { |n| Message.new("function_id" => n).administrative? }
      MessageFunction.add("newsletter"); MessageFunction.add("WELCOME")
      out["functions_added"] = MessageFunction.find_all.map(&:name)
      out["humanize"] = MessageFunction.new("group_welcome").humanize
      out["description"] = MessageFunction.new("group_welcome").description
      out["statuses"] = input["status_ids"].map { |s| m = Message.new("status_id" => s); [(m.status&.name), m.published?] }
      m = Message.new("status_id" => 1); m.published!; out["published!"] = m.status_id
      out["scopes"] = { "for_function" => Message.for_function("welcome"), "administrative" => Message.administrative,
                        "ordinary" => Message.ordinary, "published" => Message.published }
      # functional: which scopes it asks for.
      calls = []
      scope = Object.new
      scope.define_singleton_method(:belonging_to) { |g| calls << ["belonging_to", g]; Struct.new(:first).new(nil) }
      scope.define_singleton_method(:ungrouped) { calls << ["ungrouped"]; Struct.new(:first).new(:ungrouped_message) }
      Message.define_singleton_method(:for_function) { |f| calls << ["for_function", f]; scope }
      out["functional"] = [Message.functional("welcome"), Message.functional("group_invitation", 7)]
      out["functional_calls"] = calls
      # The notifier.
      module ActionMailer; class Base
        def self.radiant_layout(*) = nil
        attr_reader :log
        def initialize = (@log = [])
        %i[content_type subject recipients from sent_on body message_layout].each { |n| define_method(n) { |*a| @log << [n.to_s, a.first.is_a?(Hash) ? a.first.keys.map(&:to_s).sort : Array(a.first).join(", ")] } }
        def default_url_options = (@duo ||= {})
      end; end
      load File.join(root, "legacy/app/models/reader_notifier.rb")
      # Delivery to readers, with reader 3's send failing.
      def ReaderNotifier.deliver_message(reader, message, sender) = (raise "smtp" if reader.id == 3)
      $recorded = []
      class MessageReader; def self.find_or_create_by_message_id_and_reader_id(m, r) = Struct.new(:m, :r) { def update_attribute(k, v) = $recorded << [r, k.to_s] }.new(m, r); end
      module Rails; def self.logger = Struct.new(:x) { def warn(*) = nil }.new(nil); end
      Rd = Struct.new(:id, :activated_at, :group_ids, :email)
      all_readers = input["readers"].map { |id, act, g| Rd.new(id, act ? 1 : nil, g, "r#{id}@x.nz") }
      msg = Message.new("id" => 9, "status_id" => 1)
      out["failures"] = msg.deliver(all_readers).map(&:id)
      out["recorded"] = $recorded
      out["status_after_deliver"] = msg.status_id
      # Who each option sends to: possible readers stubbed as the message's.
      possible = all_readers.select { _1.group_ids.intersect?([10, 11]) }
      def possible.except(rs) = reject { |r| rs.map(&:id).include?(r.id) }
      def possible.inactive = select { _1.activated_at.nil? }
      msg.define_singleton_method(:possible_readers) { possible }
      msg.define_singleton_method(:recipients) { $recipients }
      out["undelivered"] = [[], [all_readers[0]]].map { |r| $recipients = r; msg.undelivered_readers.map(&:id) }
      out["inactive"] = msg.inactive_readers.map(&:id)
      out["email"] = input["configs"].map do |config|
        Radiant.const_set(:Config, config) rescue (module Radiant; end; Radiant.const_set(:Config, config))
        n = ReaderNotifier.new
        mm = Message.new("subject" => "News", "body" => "b", "layout" => nil)
        mm.define_singleton_method(:created_by) { Struct.new(:name, :email).new("Jo Admin", "jo@x.nz") }
        mm.define_singleton_method(:filtered_body) { "<p>b</p>" }
        mm.define_singleton_method(:group) { nil }
        n.message(Rd.new(1, 1, [], "r1@x.nz"), mm)
        { "log" => n.log, "host" => n.default_url_options[:host], "layout" => n.choose_layout }
      end
      # The send action.
      module Admin; class ResourceController
        def self.method_missing(*) = nil
        def self.respond_to_missing?(*) = true
      end; end
      load File.join(root, "legacy/app/controllers/admin/messages_controller.rb")
      class Group; def self.find(ids) = ids.map { |i| Struct.new(:id).new(i.to_i) }; end
      class Reader; def self.in_groups(gs) = ($in_groups = gs.map(&:id); Array.new($count, :r)); end
      class Array; def to_sentence = join(", "); end
      out["send"] = input["options"].map do |option, groups, failures, count|
        c = Admin::MessagesController.new
        sent = []; $count = count; $in_groups = nil
        m2 = Object.new
        m2.define_singleton_method(:possible_readers) { Array.new(count, :r) }
        m2.define_singleton_method(:inactive_readers) { Array.new(count, :r) }
        m2.define_singleton_method(:undelivered_readers) { Array.new(count, :r) }
        m2.define_singleton_method(:deliver) { |rs| Array.new(failures) { Struct.new(:email).new("f@x.nz") } }
        m2.define_singleton_method(:update_attribute) { |k, v| sent << ["update", k.to_s] }
        m2.define_singleton_method(:reader_message_deliveries) { o = Object.new; o.define_singleton_method(:create) { |h| sent << ["delivery", h[:target_group_ids]] }; o }
        flash = {}
        c.instance_variable_set(:@message, m2)
        c.define_singleton_method(:params) { { "delivery" => option, :group_ids => groups } }
        c.define_singleton_method(:flash) { flash }
        c.define_singleton_method(:t) { |k| k }
        c.define_singleton_method(:redirect_to) { |*| sent << ["redirect"] }
        c.define_singleton_method(:admin_message_url) { |*| "url" }
        result = begin
          c.deliver; "ok"
        rescue NoMethodError => e
          "error: #{e.name}"
        end
        { "result" => result, "flash" => flash.transform_keys(&:to_s), "sent" => sent,
          "readers" => c.instance_variable_get(:@readers)&.length, "in_groups" => $in_groups }
      end
      out["booted"] = booted.to_f
      puts JSON.generate(out)
    RUBY
    configs = [{}, { "email.prefix" => "[NZFFA] ", "email.name" => "NZFFA office", "email.address" => "office@x.nz",
                     "site.host" => "www.nzffa.org.nz", "email.layout" => "newsletter" }]
    options = [["all", nil, 0, 3], ["inactive", nil, 1, 3], ["unsent", nil, 0, 0], ["selected_groups", %w[10 11], 0, 2],
               ["selected_groups", [], 0, 0], ["selected_groups", %w[12], 1, 1], ["bogus", nil, 0, 0]]
    out, err, status = Open3.capture3(RbConfig.ruby, "-e", script, ROOT,
                                      JSON.generate(names: NAMES, status_ids: STATUS_IDS, readers: READERS, configs:, options:))
    assert status.success?, err
    [JSON.parse(out), configs, options]
  end

  def results = @results ||= old

  def same(expected, actual, message = nil) = expected.nil? ? assert_nil(actual, message) : assert_equal(expected, actual, message)

  def test_functions_and_statuses_match_the_old_code
    o, = results
    NAMES.each_with_index do |n, i|
      same(o["functions"][i], M.function(n), n.inspect)
      assert_equal o["administrative"][i], M.administrative?(n), n.inspect
    end
    assert_equal o["functions_added"], M.add_function(M.add_function(M::FUNCTIONS, "newsletter"), "WELCOME")
    assert_equal o["humanize"], M.humanize_function("group_welcome")
    assert_equal o["description"], "T(#{M.function_description_key('group_welcome')})"
    STATUS_IDS.each_with_index do |s, i|
      old_name, old_published = o["statuses"][i]
      same(old_name, M.status_name(s), s.inspect)
      assert_equal old_published, M.published?(s), s.inspect
    end
    assert_equal 1, o["published!"], "the old published! changed nothing"
  end

  def test_lists_match_the_old_sql
    o, = results
    scopes = o["scopes"]
    assert_equal({ "conditions" => ["function_id = ?", "welcome"] }, scopes["for_function"])
    assert_equal({ "conditions" => "function_id IS NOT NULL AND NOT function_id = ''" }, scopes["administrative"])
    assert_equal({ "conditions" => "function_id = '' OR function_id IS NULL" }, scopes["ordinary"])
    assert_equal({ "conditions" => "status_id >= 100" }, scopes["published"])
    [nil, "", "welcome", "unknown"].each do |f|
      assert_equal !f.nil? && f != "", M.administrative_listed?(f)
      assert_equal f.nil? || f == "", M.ordinary_listed?(f)
    end
    { nil => false, 1 => false, 99 => false, 100 => true, 101 => true }.each { |s, want| assert_equal want, M.published_listed?(s), s.inspect }
  end

  def test_old_saving_checks_and_deliveries_list
    o, = results
    assert_includes o["declared"], ["validates_presence_of", ["subject"]]
    assert_includes o["declared"], ["validates_presence_of", ["body"]]
    deliveries = o["declared"].find { _1[0] == "has_many" && _1[1][0] == "deliveries" }
    # The old cutoff was fixed when the class loaded.
    cutoff = deliveries[1][1][/\d{4}-\d\d-\d\d \d\d:\d\d:\d\d/]
    assert_equal Time.at(o["booted"]).strftime("%Y-%m-%d %H:%M:%S")[0, 16], cutoff[0, 16]
    assert_equal [[:subject, :blank, {}], [:body, :blank, {}]], M.errors(Msg.new(subject: " ", body: nil))
    assert_equal [], M.errors(Msg.new(subject: "Hi", body: "Text"))
  end

  def test_functional_messages
    o, = results
    assert_equal [["for_function", "welcome"], ["ungrouped"], ["for_function", "group_invitation"], ["belonging_to", 7]], o["functional_calls"]
    assert_equal ["ungrouped_message", nil], o["functional"], "the old code didn't fall back to the ungrouped message"
    t = ->(s) { Time.at(s) }
    messages = [Msg.new(function_id: "welcome", group_ids: [], updated_at: t.(1), created_at: t.(1)),
                Msg.new(function_id: "welcome", group_ids: [], updated_at: t.(3), created_at: t.(1)),
                Msg.new(function_id: "welcome", group_ids: [7], updated_at: t.(5), created_at: t.(1)),
                Msg.new(function_id: "welcome", group_ids: [], updated_at: nil, created_at: t.(9)),
                Msg.new(function_id: "group_invitation", group_ids: [8], updated_at: t.(2), created_at: t.(2)),
                Msg.new(function_id: "group_invitation", group_ids: [], updated_at: t.(1), created_at: t.(1))]
    assert_same messages[1], M.functional(messages, "welcome")
    assert_same messages[2], M.functional(messages, "welcome", 7)
    assert_same messages[4], M.functional(messages, :group_invitation, 8)
    # Fix: a group without its own message gets the ungrouped one.
    assert_same messages[5], M.functional(messages, "group_invitation", 7)
    assert_nil M.functional(messages, "activation")
    assert_equal [messages[1], messages[0], messages[3]], M.newest_first(messages.first(4).values_at(0, 3, 1))
  end

  def test_delivery_matches_the_old_code
    o, = results
    rs = readers
    sent = []
    failures = M.deliver(rs) { |r| raise "smtp" if r.id == 3; sent << r.id }
    assert_equal o["failures"], failures.map(&:id)
    # Any error counts, as the old rescue caught every StandardError.
    assert_equal [2, 4], M.deliver(rs) { |r| raise IOError if r.id == 2; raise ArgumentError if r.id == 4 }.map(&:id)
    assert_equal o["recorded"].map(&:first), sent
    assert_equal 1, o["status_after_deliver"], "the old send left the message a draft"
    possible = M.possible_readers(rs, [10, 11])
    assert_equal [1, 2, 3], possible.map(&:id)
    assert_equal o["undelivered"], [[], [1]].map { |d| M.recipients("unsent", readers: rs, message_group_ids: [10, 11], delivered_reader_ids: d).map(&:id) }
    assert_equal o["inactive"], M.recipients("inactive", readers: rs, message_group_ids: [10, 11], delivered_reader_ids: []).map(&:id)
    assert_equal rs, M.possible_readers(rs, [])
    assert_equal [1, 2, 3], M.recipients("selected_groups", readers: rs, message_group_ids: [12], delivered_reader_ids: [], selected_group_ids: [10, 11]).map(&:id)
    assert_equal [], M.recipients("selected_groups", readers: rs, message_group_ids: [], delivered_reader_ids: [], selected_group_ids: [])
    assert_nil M.recipients("bogus", readers: rs, message_group_ids: [], delivered_reader_ids: [])
  end

  def test_send_action_matches_the_old_page_apart_from_the_fixes
    o, _, options = results
    options.each_with_index do |(option, groups, failures, count), i|
      old = o["send"][i]
      if option == "bogus"
        assert_equal [["redirect"]], old["sent"]
        next
      end
      selected = option == "selected_groups" ? groups.map(&:to_i) : nil
      got = M.outcome(failures:, readers: count, selected_group_ids: selected)
      notice = old["flash"]["error"] ? :all_failed : (old["flash"]["notice"] == "reader_extension.some_deliveries_failed" ? :some_failed : :delivered)
      assert_equal notice, got[:notice], "#{option} #{i}: #{old.inspect}"
      if notice == :all_failed
        assert_equal [["redirect"]], old["sent"]
        refute got.key?(:status_id)
      else
        assert_equal ["update", "sent_at"], old["sent"][0]
        assert_equal M::PUBLISHED, got[:status_id]
        if selected
          assert_equal selected, old["in_groups"], "#{option} #{i}"
          assert_equal ["delivery", selected], old["sent"][1], "#{option} #{i}"
        else
          # Fix: the old page failed here, after sending, without recording.
          assert_equal "error: map", old["result"], "#{option} #{i}"
          assert_equal [], got[:target_group_ids]
        end
      end
    end
  end

  def test_email_matches_the_old_notifier_apart_from_the_fixes
    o, configs = results
    configs.each_with_index do |config, i|
      old = o["email"][i]
      log = old["log"].to_h
      got = M.email(to: "r1@x.nz", subject: "News", config:, sender_name: "Jo Admin", sender_address: "jo@x.nz")
      assert_equal log["recipients"], got[:to]
      assert_equal log["from"], got[:from]
      assert_equal log["content_type"], got[:content_type]
      assert_equal old["host"], got[:host]
      assert_equal old["layout"], got[:layout]
      assert_equal %w[group host message reader reply_to sender site title], log["body"]
      # The old notifier set the subject twice, the second time without the
      # prefix, and never set Reply-To.
      assert_equal "News", old["log"].select { _1[0] == "subject" }.last[1]
      refute log.key?("reply_to")
      assert_equal "#{config['email.prefix']}News", got[:subject]
      assert_equal config["email.address"] || "jo@x.nz", got[:reply_to]
    end
  end

  def test_delivered_readers_up_to_now
    now = Time.at(1000)
    deliveries = [Delivery.new(1, Time.at(10)), Delivery.new(2, nil), Delivery.new(3, Time.at(999)), Delivery.new(4, Time.at(1001)),
                  Delivery.new(5, now)]
    assert_equal [1, 3, 5], M.delivered_reader_ids(deliveries, now:)
    assert M.delivered_to?([1, 3], 3)
    assert_same deliveries[2], M.delivery_to(deliveries, 3, now:)
    assert_nil M.delivery_to(deliveries, 4, now:)
  end
end
