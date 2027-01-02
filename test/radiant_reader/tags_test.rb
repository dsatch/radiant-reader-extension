require "test_helper"
require "json"
require "open3"
require "rbconfig"
require "erb"
require "minitest/mock"
require "radius"
require_relative "../support/tag_fixtures"

# Renders the same templates through the old tag modules and the port,
# with Radius and the shared fixtures, and compares what they give.
class TagsTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  T = RadiantReader::Tags
  W = TagFixtures::World

  FIELDS = T::READER_FIELDS.map { "<r:reader:#{_1}/>" }.join("|")
  RFIELDS = T::RECIPIENT_FIELDS.map { "<r:recipient:#{_1}/>" }.join("|")
  ORG = "<r:reader:organisation/>[<r:reader:if_organisation>has</r:reader:if_organisation>" \
        "<r:reader:unless_organisation>none</r:reader:unless_organisation>]"
  ROW = "<r:reader:name/>;"
  MSG = "<r:message:subject/>|<r:message:body/>|<r:message:url/>|<r:message:link/>|" \
        "<r:message:link class=\"x\" Title=\"T\">go</r:message:link>"

  # page, current reader id, allow registration, template, and how the
  # port differs: nil for not at all, or a list of :escape (reader-typed
  # text is escaped), :joined (loops join their results) and :inherited
  # (compare with the old tags given the inherited groups). Templates
  # with other fixes are checked one by one in the tests below.
  CASES = [
    ["open", 1, true, "<r:reader_css/><r:reader_js/>"],
    ["open", 1, true, "<r:reader>#{FIELDS}</r:reader>"],
    ["open", 2, true, "<r:reader>#{FIELDS}</r:reader>", [:escape]],
    ["open", 4, true, "<r:reader>#{FIELDS}</r:reader>"],
    ["open", nil, true, "<r:reader>x</r:reader>|<r:if_reader>in</r:if_reader><r:unless_reader>out</r:unless_reader>"],
    ["open", 3, true, "<r:reader>x</r:reader>|<r:if_reader>in</r:if_reader><r:unless_reader>out</r:unless_reader>"],
    ["cached", 3, true, "<r:reader>x</r:reader>|<r:if_reader>in</r:if_reader><r:unless_reader>out</r:unless_reader>"],
    ["cached", nil, true, "<r:reader id=\"3\"><r:reader:name/></r:reader>|<r:if_reader id=\"1\">in</r:if_reader>"],
    ["open", nil, true, "<r:reader id=\"9\">x</r:reader>"],
    ["profile", 1, true, "<r:reader><r:reader:name/></r:reader>|<r:if_reader>in</r:if_reader>"],
    ["directory", 1, true, "<r:reader>x</r:reader><r:unless_reader>none</r:unless_reader>"],
    ["open", 1, true, "<r:reader>#{ORG}</r:reader>"],
    ["open", 2, true, "<r:reader>#{ORG}</r:reader>", [:escape]],
    ["open", 3, true, "<r:reader>#{ORG}</r:reader>"],
    ["open", 4, true, "<r:reader>#{ORG}</r:reader>"],
    ["open", 1, true, "<r:reader><r:reader:postal_address/></r:reader>"],
    ["open", 2, true, "<r:reader><r:reader:postal_address newline=\"<br/>\"/></r:reader>", [:escape]],
    ["open", 3, true, "<r:reader><r:reader:postal_address newline=\", \"/></r:reader>"],
    ["open", 4, true, "<r:reader><r:reader:postal_address/></r:reader>"],
    ["open", 1, true, "<r:reader:controls/>"],
    ["open", 3, true, "<r:reader:controls/>"],
    ["open", 2, true, "<r:reader:controls/>", [:escape]],
    ["cached", 1, true, "<r:reader_welcome/>"],
    ["rails", 1, true, "<r:reader_welcome/>"],
    ["open", 1, true, "<r:reader id=\"3\"><r:reader:controls/><r:reader:name/></r:reader>"],
    ["open", 1, true, "<r:reader_access/>|<r:reader_access unrestricted_string=\"everyone\"/>"],
    ["home", 1, true, "<r:reader_access/>|<r:reader_access><r:groups:each>[<r:group:name/>]</r:groups:each></r:reader_access>", [:joined]],
    ["inner", 1, true, "<r:reader_access/>", [:inherited]],
    ["deep", 1, true, "<r:reader_access/>|<r:reader_access><r:groups:each>[<r:group:name/>]</r:groups:each></r:reader_access>", %i[inherited joined]],
    ["directory", 1, true, "<r:reader_access/>"],
    ["directory", 1, true, "<r:readers:each>#{ROW}</r:readers:each>", %i[joined escape]],
    ["profile", 1, true, "<r:readers:each order=\"desc\">#{ROW}</r:readers:each>", [:joined]],
    ["open", 1, true, "<r:readers:each by=\"email\" order=\"desc\" limit=\"2\" offset=\"1\"><r:reader:email/>;</r:readers:each>", [:joined]],
    ["open", 1, true, "<r:readers:each by=\"post_city\">#{ROW}</r:readers:each>", %i[joined escape]],
    ["open", 1, true, "<r:readers:each paginated=\"true\" per_page=\"3\">#{ROW}</r:readers:each>", [:joined]],
    ["open", 1, true, "<r:readers:each paginated=\"true\">#{ROW}</r:readers:each>", %i[joined escape]],
    ["profile", 1, true, "<r:readers:each order=\" desc \">#{ROW}</r:readers:each>", [:joined]],
    ["open", 1, true, "<r:readers:each paginated=\"false\" per_page=\"1\" limit=\"2\">#{ROW}</r:readers:each>", [:joined]],
    ["open", 1, true, "<r:reader_list/>"],
    ["open", 1, true, "<r:truncated words=\"2\">one two</r:truncated>|<r:truncated chars=\"5\" omission=\"~\">abcde</r:truncated>"],
    ["open", 1, true, "<r:truncated words=\"3\">one two three four</r:truncated>|<r:truncated words=\"4\">one two</r:truncated>"],
    ["open", 1, true, "<r:truncated length=\"2\" omission=\"...\">one <b>two</b> three</r:truncated>"],
    ["open", 1, true, "<r:truncated words=\"2\" allow_html=\"true\">one <b>two</b> three</r:truncated>"],
    ["open", 1, true, "<r:truncated chars=\"12\">abcdefghijklmnop</r:truncated>|<r:truncated chars=\"5\">abcdefghij</r:truncated>"],
    ["open", 1, true, "<r:truncated chars=\"20\" omission=\"~\">short</r:truncated>|<r:truncated chars=\"4\" omission=\"~\">abcdef</r:truncated>"],
    ["open", 1, true, "<r:truncated words=\"0\">a b</r:truncated>|<r:truncated words=\"2\"> </r:truncated>"],
    ["open", 1, true, "<r:truncate words=\"2\">a b c</r:truncate>"],
    ["open", 1, true, "<r:group id=\"10\"><r:group:name/>|<r:group:description/>|<r:group:url/></r:group>"],
    ["open", 1, true, "<r:group name=\"Waikato\"><r:group:name/>|<r:group:url/></r:group>|<r:group id=\"99\">x</r:group>|<r:group>y</r:group>"],
    ["home", 1, true, "<r:group><r:group:name/></r:group>|<r:group id=\"99\"><r:group:name/></r:group>"],
    ["open", 1, true, "<r:group id=\"10\"><r:group:homepage><r:reader_access/></r:group:homepage></r:group>|<r:group id=\"11\"><r:group:homepage>x</r:group:homepage></r:group>"],
    ["deep", 1, true, "<r:group id=\"12\"><r:group:homepage><r:reader_access/></r:group:homepage></r:group>", [:inherited]],
    ["open", 1, true, "<r:group id=\"10\"><r:group:if_messages>y</r:group:if_messages><r:group:unless_messages>n</r:group:unless_messages><r:group:messages:each>{#{MSG}}</r:group:messages:each></r:group>", [:joined]],
    ["open", 1, true, "<r:group id=\"11\"><r:group:messages:each>{#{MSG}}</r:group:messages:each></r:group>", [:joined]],
    ["open", 1, true, "<r:group id=\"12\"><r:group:if_messages>y</r:group:if_messages><r:group:unless_messages>n</r:group:unless_messages></r:group>"],
    ["open", 1, true, "<r:group id=\"10\"><r:group:subgroups:each>[<r:group:name/>]</r:group:subgroups:each></r:group>"],
    ["open", 1, true, "<r:group id=\"10\"><r:group:subgroups:each by=\" name \" order=\"DESC\">[<r:group:name/>]</r:group:subgroups:each></r:group>"],
    ["open", 1, true, "<r:group id=\"10\"><r:group:subgroups:each by=\"nope\">x</r:group:subgroups:each></r:group>"],
    ["open", 1, true, "<r:group id=\"10\"><r:group:subgroups:each order=\"up\">x</r:group:subgroups:each></r:group>"],
    ["open", 1, true, "<r:message:subject/>"],
    ["email", nil, true, "<r:site:name/>|<r:site:url/>|<r:site:login_url/>"],
    ["email", nil, true, "<r:recipient>#{RFIELDS}</r:recipient>", [:escape]],
    ["email2", nil, true, "<r:recipient>#{RFIELDS}</r:recipient>"],
    ["email", nil, true, "<r:recipient:organisation/>[<r:recipient:if_organisation>has</r:recipient:if_organisation><r:recipient:unless_organisation>none</r:recipient:unless_organisation>]", [:escape]],
    ["email2", nil, true, "<r:recipient:organisation/>[<r:recipient:if_organisation>has</r:recipient:if_organisation><r:recipient:unless_organisation>none</r:recipient:unless_organisation>]"],
    ["email", nil, true, "<r:recipient:password/>[<r:recipient:if_clear_password>y</r:recipient:if_clear_password><r:recipient:unless_clear_password>n</r:recipient:unless_clear_password>]", [:escape]],
    ["email2", nil, true, "<r:recipient:password/>[<r:recipient:if_clear_password>y</r:recipient:if_clear_password><r:recipient:unless_clear_password>n</r:recipient:unless_clear_password>]"],
    ["email3", nil, true, "<r:recipient:password/>[<r:recipient:if_clear_password>y</r:recipient:if_clear_password><r:recipient:unless_clear_password>n</r:recipient:unless_clear_password>]"],
    ["email", nil, true, "<r:recipient:url/>|<r:recipient:edit_preferences_url/>|<r:recipient:edit_url/>|<r:recipient:edit_profile_url/>|<r:recipient:activation_url/>|<r:recipient:repassword_url/>"],
    ["email", nil, true, "<r:recipient:if_activated>a</r:recipient:if_activated><r:recipient:unless_activated>u</r:recipient:unless_activated>"],
    ["email2", nil, true, "<r:recipient:if_activated>a</r:recipient:if_activated><r:recipient:unless_activated>u</r:recipient:unless_activated>"],
    ["email", nil, true, "<r:group><r:group:name/></r:group>|<r:sender>s</r:sender>"],
    ["email2", nil, true, "<r:group><r:group:name/></r:group>"],
    ["email_nobody", nil, true, "<r:recipient:name/>|<r:site:name/>"],
    ["open", 1, true, "<r:site:name/>|<r:recipient:name/>|<r:sender:name/>"]
  ].freeze

  # Cases where the port fixes something, checked one by one.
  FIXES = {
    sender: ["email", nil, true, "<r:sender:name/>|<r:sender:address/>"],
    group_attr: ["open", 1, true, "<r:readers:each group=\"11\">#{ROW}</r:readers:each>"],
    group_name: ["open", 1, true, "<r:readers:each group=\"Members\" by=\"id\">#{ROW}</r:readers:each>"],
    no_group: ["open", 1, true, "<r:readers:each group=\"Nobody\">#{ROW}</r:readers:each>"],
    bad_by: ["open", 1, true, "<r:readers:each by=\"phone\">x</r:readers:each>"],
    bad_order: ["open", 1, true, "<r:readers:each order=\"sideways\">x</r:readers:each>"],
    site_outside_email: ["open", 1, true, "<r:site>[in]</r:site>|<r:site:name/>|<r:site:login_url/>"],
    signed_out_controls: ["open", nil, true, "<r:reader:controls/>|<r:reader_welcome/>"],
    signed_out_closed: ["open", nil, false, "<r:reader_welcome/>"],
    truncated: ["open", 1, true, "<r:truncated>#{(1..35).map { "w#{_1}" }.join(' ')}</r:truncated>|<r:truncated>a b</r:truncated>"]
  }.freeze

  ALL = CASES.map { _1.first(4) } + FIXES.values

  # Runs the old tags: Radiant's tag modules on a stand-in Page, with
  # ActiveRecord, ActionView and the routes stubbed, each template
  # rendered as Radiant's page context does. inherited: whether a page's
  # groups are its inherited ones.
  def old(inherited)
    script = <<~'RUBY'
      require "json"; require "tmpdir"; require "fileutils"
      root, radius, input = ARGV[0], ARGV[1], JSON.parse(ARGV[2])
      $LOAD_PATH.unshift(radius); require "radius"
      require File.join(root, "test/support/tag_fixtures")
      W = TagFixtures::World
      stubs = Dir.mktmpdir
      %w[sanitize sanitize/config/generous snail_helpers color].each do |f|
        File.join(stubs, "#{f}.rb").then { |p| FileUtils.mkdir_p(File.dirname(p)); File.write(p, "") }
      end
      $LOAD_PATH.unshift(stubs)
      class Object; def blank? = respond_to?(:empty?) ? empty? : !self; end
      class String; def blank? = self !~ /\S/; def mb_chars = self; end
      class NilClass; def blank? = true; end
      class Hash
        def symbolize_keys = transform_keys(&:to_sym)
        def reverse_merge!(other) = replace(other.merge(self))
      end
      class Array; def extract_options! = last.is_a?(Hash) ? pop : {}; end
      module SnailHelpers; end
      module Admin; module RegionsHelper; end; end
      module ActiveSupport; module Deprecation; def self.warn(m, *) = $log << m; end; end
      $log = []
      module Rails; def self.logger = Struct.new(:x) { def warn(m) = $log << m }.new(nil); end
      module I18n; def self.t(key, values = {}) = W.t(key, **values); end
      module ActionView
        class Base; def strip_tags(html) = W.strip_tags(html); end
        module Helpers; module TextHelper
          # Rails 2.3.18's truncate (actionpack, MIT licence).
          def truncate(text, *args)
            options = args.extract_options!
            options.reverse_merge!(:length => 30, :omission => "...")
            if text
              l = options[:length] - options[:omission].mb_chars.length
              chars = text.mb_chars
              (chars.length > options[:length] ? chars[0...l] + options[:omission] : text).to_s
            end
          end
        end; end
      end
      module Radiant
        Config = {}
        module Taggable
          def self.included(base) = base.extend(ClassMethods)
          def render_tag(name, tag_binding)
            m = method("tag:#{name}")
            m.arity == 0 ? m.call : m.call(tag_binding)
          end
          def tags = methods.grep(/^tag:/).map { _1.to_s[4..] }.sort
          def warn_of_tag_deprecation(tag_name, options = {})
            message = +"Deprecated radius tag <r:#{tag_name}>"
            message << " Please use <r:#{options[:substitute]}> instead." if options[:substitute]
            ActiveSupport::Deprecation.warn(message)
          end
          module ClassMethods
            def included(base) = base.extend(ClassMethods)
            def desc(*) = nil
            def tag(name, &block) = define_method("tag:#{name}", &block)
            def deprecated_tag(name, options = {})
              tag(name) do |tag|
                warn_of_tag_deprecation(name, options)
                tag.render(options[:substitute], tag.attr.dup, &tag.block) if options[:substitute]
              end
            end
          end
        end
      end
      load File.join(root, "legacy/app/helpers/reader_helper.rb")
      %w[group_tags message_tags reader_tags].each { load File.join(root, "legacy/lib/#{_1}.rb") }
      class Page
        include ReaderTags
        attr_accessor :inherited_mode
        def pagination_parameters = TagFixtures::PAGINATION.dup
        # Radiant 1.1.4's StandardTags#pagination_find_options (MIT).
        def pagination_find_options(tag)
          attr = tag.attr.symbolize_keys
          if attr[:paginated] == 'true'
            pagination_parameters.merge(attr.slice(:per_page))
          else
            false
          end
        end
        def method_missing(name, *args) = name.to_s =~ /_(url|path)\z/ ? W.url(name, *args.reject { _1.is_a?(Hash) }, **(args.find { _1.is_a?(Hash) } || {})) : super
        def respond_to_missing?(name, include_private = false) = name.to_s =~ /_(url|path)\z/ || super
      end
      class RailsPage < Page; end
      class ReaderPage < Page; end
      class MessagePage < Page; end
      # The old database, over the shared fixtures.
      class Scope
        def initialize(records) = @records = records
        def scoped(options)
          records = W.sort(@records, options[:order], TagFixtures::READER_COLUMNS)
          Scope.new(W.limit(records, options[:limit], options[:offset]))
        end
        def size = @records.size
        def all = @records
        def paginate(params) = W.paginate(@records, page: params[:page], per_page: params[:per_page])
      end
      # A group's messages, with the old Message model's SQL scopes.
      class MessageScope
        def initialize(records) = @records = records
        def ordinary = MessageScope.new(@records.select { _1.function_id.nil? || _1.function_id == "" })
        def published = MessageScope.new(@records.select { !_1.status_id.nil? && _1.status_id >= 100 })
        def any? = @records.any?
        def each(&) = @records.each(&)
      end
      class Reader
        class << self; attr_accessor :current, :world; end
        def self.find_by_id(id) = world.reader(id)
        def self.scoped(*) = Scope.new(world.readers)
      end
      class Group
        Column = Struct.new(:name)
        class << self; attr_accessor :world; end
        def self.find_by_id(id) = world.group(id.to_i)
        def self.find_by_name(name) = world.group_by_name(name)
        def self.columns = TagFixtures::GROUP_COLUMNS.map { Column.new(_1) }
      end
      # Radiant's PageContext: a tag's error shows on the page.
      class Context < Radius::Context
        def initialize(page)
          super()
          globals.page = page
          page.tags.each { |name| define_tag(name) { |b| page.render_tag(name, b) } }
          define_tag("pagination") { |tag| "PAGES(#{tag.locals.paginated_list.total_pages})" if tag.locals.paginated_list }
        end
        def dup
          rv = self.class.new(globals.page)
          rv.globals = globals.dup
          rv.definitions = definitions.dup
          rv
        end
        def render_tag(name, attributes = {}, &block)
          binding = @tag_binding_stack.last
          super
        rescue Exception => e
          @tag_binding_stack.pop unless @tag_binding_stack.last == binding
          "<div><strong>#{e.message}</strong></div>"
        end
      end
      inherited = input["inherited"]
      out = input["cases"].map do |key, reader, allow, template|
        world = W.new(lambda { |kind| { "rails" => RailsPage, "reader" => ReaderPage, "message" => MessagePage }.fetch(kind, Page).new })
        Reader.world = world; Group.world = world
        Reader.current = reader && world.reader(reader)
        Radiant::Config["reader.allow_registration?"] = allow
        page = world.pages[key]
        world.groups.each do |g|
          m = MessageScope.new(g.messages)
          g.define_singleton_method(:messages) { m }
          kids = world.children(g)
          children = Object.new
          children.define_singleton_method(:all) { |o| W.sort(kids, o[:order], TagFixtures::GROUP_COLUMNS) }
          g.define_singleton_method(:children) { children }
        end
        world.pages.each do |k, p|
          groups = inherited && !p.is_a?(ReaderPage) ? world.chain(k).flatten.uniq : world.chain(k).first
          p.define_singleton_method(:groups) { groups }
          p.instance_variable_set(:@mailer_vars, p.mailer_vars) if p.respond_to?(:mailer_vars)
          if p.is_a?(ReaderPage)
            visible = p.readers
            p.define_singleton_method(:readers) { Scope.new(visible) }
          end
        end
        $log = []
        [Radius::Parser.new(Context.new(page), tag_prefix: "r").parse(template), $log]
      end
      tags = Page.new.tags
      puts JSON.generate(out: out, tags: tags)
    RUBY
    radius = Gem.loaded_specs["radius"].full_require_paths.first
    out, err, status = Open3.capture3(RbConfig.ruby, "-e", script, ROOT, radius, JSON.generate(cases: ALL, inherited:))
    assert status.success?, err
    JSON.parse(out.force_encoding("UTF-8"))
  end

  # What the engine will give the tags, over the shared fixtures.
  class Env
    attr_reader :log

    def initialize(world, current, allow)
      @world, @current, @allow, @log = world, current, allow, []
    end

    def current_reader = @current && @world.reader(@current)
    def find_reader(id) = @world.reader(id)
    def find_group(id: nil, name: nil) = id ? @world.group(id.to_i) : @world.group_by_name(name)
    def all_readers = @world.readers

    def query_readers(readers, group:, order:, limit:, offset:)
      readers = readers.select { _1.group_ids.include?(group.id) } if group
      W.limit(W.sort(readers, order, TagFixtures::READER_COLUMNS), limit, offset)
    end

    def pagination_parameters = TagFixtures::PAGINATION.dup
    def paginate(readers, options) = W.paginate(readers, page: options[:page], per_page: options[:per_page])
    def all(readers) = readers
    def reader_columns = TagFixtures::READER_COLUMNS
    def group_columns = TagFixtures::GROUP_COLUMNS
    def subgroups(group, order:) = W.sort(@world.children(group), order, TagFixtures::GROUP_COLUMNS)
    def group_messages(group) = group.messages
    def page_group_chain(page) = @world.chain(page.key)
    def rails_page?(page) = page.instance_variable_get(:@rails)
    def allow_registration? = @allow
    def strip_tags(html) = W.strip_tags(html)
    def asset_path(name) = { "reader.css" => "/stylesheets/reader.css", "reader.js" => "/javascripts/reader.js" }.fetch(name)
    def t(key, **values) = W.t(key, **values)
    def warn(message) = @log << message
    def url(route, *args, **options) = W.url(route, *args, **options)
    # Radiant's own r:site just expands. Each call is counted.
    def radiant_tag(name, tag)
      (@radiant ||= []) << name
      tag.expand
    end

    def radiant_calls = @radiant || []
  end

  def render(key, reader, allow, template)
    world = W.new(lambda { |kind| Object.new.tap { _1.instance_variable_set(:@rails, kind == "rails") } })
    env = Env.new(world, reader, allow)
    context = Class.new(Radius::Context) do
      def render_tag(name, attributes = {}, &block)
        binding = @tag_binding_stack.last
        super
      rescue StandardError => e
        @tag_binding_stack.pop unless @tag_binding_stack.last == binding
        "<div><strong>#{e.message}</strong></div>"
      end
    end.new
    T.define_on(context)
    context.define_tag("pagination") { |tag| "PAGES(#{tag.locals.paginated_list.total_pages})" if tag.locals.paginated_list }
    context.globals.page = world.pages[key]
    context.globals.reader_env = env
    @env = env
    [Radius::Parser.new(context, tag_prefix: "r").parse(template), env.log]
  end

  # The port, with its loops returning their results as the old ones did.
  def render_unjoined(*args) = T.stub(:join, ->(results) { results.to_s }) { render(*args) }

  # The old output with each reader-typed value escaped, as it is
  # written plainly or inside the old loops' bracketed lists.
  def escaped(text)
    TagFixtures::NASTY.sort_by { -_1.length }.reduce(text) do |t, v|
      e = ERB::Util.html_escape(v)
      t.gsub(v.inspect[1..-2], e.inspect[1..-2]).gsub(v, e)
    end
  end

  def own = @@own ||= old(false)
  def inherited = @@inherited ||= old(true)

  def test_every_tag_is_kept
    assert_equal own["tags"], T.names - ["absolutize_relative_links"]
    assert_equal 85, T.names.size, "82 tags, the 2 old names that render their replacements, and NZFFA's absolutize_relative_links"
  end

  def test_templates_match_the_old_tags
    CASES.each_with_index do |(key, reader, allow, template, diffs), i|
      diffs ||= []
      old_out, old_log = (diffs.include?(:inherited) ? inherited : own)["out"][i]
      args = [key, reader, allow, template]
      got, log = diffs.include?(:joined) ? render_unjoined(*args) : render(*args)
      expected = diffs.include?(:escape) ? escaped(old_out) : old_out
      assert_equal expected, got, "case #{i}: #{template}"
      assert_equal old_log, log, "case #{i} log"
      refute_equal old_out, got, "case #{i} should differ" if diffs.include?(:escape)
      next unless diffs.include?(:joined)

      assert_equal got.gsub(/\["|", "|"\]/, "").gsub('\\"', '"'), render(*args).first.gsub('\\"', '"'), "case #{i} joined"
    end
  end

  def test_loops_join_their_results
    assert_equal "Al Zed;Ann Bee;Cy &lt;b&gt;Dee&lt;/b&gt; &amp; &quot;co&quot;;",
                 render("directory", 1, true, "<r:readers:each>#{ROW}</r:readers:each>").first
    assert_match(/\A\["Al Zed;", /, own["out"][CASES.index { _1[0] == "directory" && _1[3].include?("readers:each") }][0])
    assert_equal "[Members]", render("home", 1, true, "<r:reader_access><r:groups:each>[<r:group:name/>]</r:groups:each></r:reader_access>").first
    assert_equal "Al Zed;Ann Bee;Bo Ray;PAGES(2)",
                 render("open", 1, true, "<r:readers:each paginated=\"true\" per_page=\"3\">#{ROW}</r:readers:each>").first
  end

  def test_reader_access_lists_inherited_groups
    assert_equal "unrestricted", own["out"][CASES.index { _1[0] == "inner" }][0], "the old tag, by the page's own groups"
    assert_equal "Members", render("inner", 1, true, "<r:reader_access/>").first
    assert_equal "Waikato,Members", render("deep", 1, true, "<r:reader_access/>").first
  end

  def fix(name) = ALL.index(FIXES[name])
  def old_fix(name) = own["out"][fix(name)][0]

  def test_sender_tags_show_the_sender
    assert_equal "|", old_fix(:sender)
    assert_equal "STNZ office|office@stnz.nz", render(*FIXES[:sender]).first
  end

  def test_readers_by_group
    # Ruby reads the old line's group before assigning it, so it failed
    # before it reached the missing in_group.
    assert_match(/\A<div><strong>undefined local variable or method [`']group'/, old_fix(:group_attr))
    assert_equal "Al Zed;Cy &lt;b&gt;Dee&lt;/b&gt; &amp; &quot;co&quot;;", render(*FIXES[:group_attr]).first
    assert_equal "Ann Bee;Cy &lt;b&gt;Dee&lt;/b&gt; &amp; &quot;co&quot;;", render(*FIXES[:group_name]).first
    assert_equal "<div><strong>r:readers:each: no group Nobody</strong></div>", render(*FIXES[:no_group]).first
  end

  def test_readers_order_is_checked_before_the_query
    assert_match(/Unknown column 'phone'/, old_fix(:bad_by))
    assert_equal "<div><strong>`by' attribute of `each' tag must be set to a valid field name</strong></div>", render(*FIXES[:bad_by]).first
    assert_match(/SQL syntax near 'SIDEWAYS'/, old_fix(:bad_order))
    assert_equal %(<div><strong>`order' attribute of `each' tag must be set to either "asc" or "desc"</strong></div>), render(*FIXES[:bad_order]).first
  end

  # Dean, 19 Dec 2026: the signed-out greeting uses the locale text that
  # exists (the old key, under navigation, didn't), and asks only for a
  # log-in when registration is off, where the old tag showed nothing.
  def test_signed_out_controls_use_the_existing_greeting
    greeting = "T(reader_extension.%swelcome_please_log_in;login_url=URL(reader_login_url);register_url=URL(registration_url))"
    assert_equal %(|<div class="controls"><p>#{format(greeting, 'navigation.').sub('registration_url', 'new_reader_url')}</p></div>), old_fix(:signed_out_controls)
    assert_equal %(|<div class="controls"><p>#{format(greeting, '')}</p></div>), render(*FIXES[:signed_out_controls]).first
    assert_equal "", old_fix(:signed_out_closed), "the old tag showed nothing"
    assert_equal %(<div class="controls"><p>T(reader_extension.welcome_please_log_in_only;login_url=URL(reader_login_url);register_url=URL(registration_url))</p></div>),
                 render(*FIXES[:signed_out_closed]).first
  end

  def test_site_is_radiants_outside_email
    only = "<div><strong>r:site currently only works in email</strong></div>"
    assert_equal "#{only}|#{only}|#{only}", old_fix(:site_outside_email)
    assert_equal "[in]|#{only}|#{only}", render(*FIXES[:site_outside_email]).first
    assert_equal %w[site site site], @env.radiant_calls, "Radiant's r:site, then the reader's subtags"
    assert_equal "x", render("email", nil, true, "<r:site>x</r:site>").first
    assert_empty @env.radiant_calls, "in email, the reader's own"
  end

  def test_truncated_defaults_to_30_words
    words = (1..35).map { "w#{_1}" }
    assert_equal "#{words.join(' ')}&hellip;|a b&hellip;", old_fix(:truncated)
    assert_equal "#{words.first(30).join(' ')}&hellip;|a b", render(*FIXES[:truncated]).first
  end

  def test_truncated_keeps_a_space_between_paragraphs
    short = ->(html, given = 'words="9"') { render("open", 1, true, "<r:truncated #{given}>#{html}</r:truncated>").first }
    assert_equal "newsletter Once you register", short["<div><p>newsletter</p><p>Once <b>you</b></p></div><p>register</p>"]
    assert_equal "a b c d", short['a<br>b<br />c<h3 class="x">d</h3>']
    assert_equal "a b c", short["<ul><li><strong>a</strong></li><li><em>b</em></li></ul>c"]
    assert_equal "half-way, done.", short["<p>ha<b>lf</b>-<i>way</i>, <a href=\"/\">done</a>.</p>"], "no space within a word"
    assert_equal "a\nb c~", short["<p>a</p>\n<p>b</p><p>cde</p>", 'chars="6" omission="~"'], "one only, and none at the ends"
    assert_equal "<p>a</p><p>b</p>", short["<p>a</p><p>b</p>", 'words="9" allow_html="true"']
  end

  def test_postal_address_leaves_missing_lines_empty
    assert_equal "1 &lt;Lane&gt;<br/><br/><br/>", render("open", 2, true, "<r:reader><r:reader:postal_address newline=\"<br/>\"/></r:reader>").first
    assert_equal "\n\n\n", render("open", 4, true, "<r:reader><r:reader:postal_address/></r:reader>").first
  end

  def test_recipient_password_kept
    assert_equal "p&lt;w&gt;&amp;d[y]", render("email", nil, true, CASES[CASES.index { _1[0] == "email" && _1[3].include?("password") }][3]).first
    assert_equal "<encrypted>[n]", render("email2", nil, true, CASES[CASES.index { _1[0] == "email2" && _1[3].include?("password") }][3]).first
  end
end
