require "test_helper"
require "json"
require "open3"
require "rbconfig"

class GroupsTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  G = RadiantReader::Groups

  Group = Struct.new(:id, :name, :slug, :ancestry, :position, keyword_init: true)

  # A tree with gaps, ids over 9 (so string order differs from number
  # order), an orphan whose parent is missing, and ties in position.
  TREE = [
    { "id" => 13, "name" => "Empty ancestry", "ancestry" => "", "position" => 4 },
    { "id" => 1, "name" => "Branches", "ancestry" => nil, "position" => 2 },
    { "id" => 12, "name" => "Waikato", "ancestry" => "1", "position" => 1 },
    { "id" => 2, "name" => "Members", "ancestry" => nil, "position" => 1 },
    { "id" => 3, "name" => "Taupo", "ancestry" => "1/12", "position" => nil },
    { "id" => 4, "name" => "Auckland", "ancestry" => "1", "position" => 1 },
    { "id" => 10, "name" => "Council", "ancestry" => nil, "position" => 0 },
    { "id" => 5, "name" => "Rotorua", "ancestry" => "1/12", "position" => "3" },
    { "id" => 14, "name" => "Tokoroa", "ancestry" => "1/12", "position" => 10 },
    { "id" => 6, "name" => "Lost", "ancestry" => "1/99", "position" => 1 },
    { "id" => 7, "name" => "Deep", "ancestry" => "1/12/3", "position" => 1 },
    { "id" => 11, "name" => "Officers", "ancestry" => "10", "position" => 1 },
    { "id" => 8, "name" => "Old", "ancestry" => "1/4", "position" => 2 },
    { "id" => 9, "name" => "Older", "ancestry" => "1/4/8", "position" => 0 }
  ].freeze
  ANCESTRIES = [nil, "", "1", "12", "1/2", "1/12", "1/12/3", "12/1", "1/120", "11", "1/1", "x", "1//2", "1/2\n", "/1", "3", "1/30", "30", "1/3/0"].freeze
  NAMES = ["Waikato Branch", "  Farm Forestry & Trees ", "Māori Land Trusts", "Hawke's Bay", nil, "", "C++/Java"].freeze

  def group(h) = Group.new(**h.transform_keys(&:to_sym).slice(:id, :name, :slug, :ancestry, :position))

  # Runs the old Group model in a separate Ruby, with ActiveRecord stubbed
  # and the real ancestry 1.2.4 (copied in test/legacy/ancestry), and
  # prints what each rule gives.
  def old
    script = <<~'RUBY'
      require "json"
      root = ARGV[0]; input = JSON.parse(ARGV[1].dup.force_encoding("UTF-8"))
      # activesupport 2.3.18's blank?.
      class Object; def blank? = respond_to?(:empty?) ? empty? : !self; def present? = !blank?; end
      class String; def blank? = self !~ /\S/; end
      # activesupport 2.3.18's humanize, without custom inflections.
      class String; def humanize = gsub(/_id$/, "").gsub(/_/, " ").capitalize; end
      # Radiant's String#slugify, but on the stringex the port uses.
      require "stringex_lite"
      class String; def slugify = remove_formatting.downcase.replace_whitespace("-").collapse("-"); end
      $LOADED_FEATURES << "ancestry.rb"
      module ActiveSupport; OrderedHash = Hash; end
      $declared = []
      class Class
        def cattr_accessor(*names)
          names.each do |n|
            var = :"@@#{n}"
            class_variable_set(var, nil) unless class_variable_defined?(var)
            define_singleton_method(n) { class_variable_get(var) }
            define_singleton_method(:"#{n}=") { |v| class_variable_set(var, v) }
            define_method(n) { self.class.class_variable_get(var) }
          end
        end
        def cattr_reader(*names) = cattr_accessor(*names)
      end
      module ActiveRecord; class Base
        RECORDED = %i[validates_presence_of validates_uniqueness_of validates_format_of validate before_validation before_save before_destroy]
        def self.method_missing(name, *args, &block)
          $declared << [name.to_s, args.map { |a| a.is_a?(Regexp) ? a.source : (a.is_a?(Hash) ? a.transform_values { |v| v.is_a?(Regexp) ? v.source : v.to_s } : a.to_s) }] if RECORDED.include?(name)
          nil
        end
        def self.respond_to_missing?(*) = true
        def self.table_name = "groups"
        def self.primary_key = "id"
        def self.default_scope(o) = (@default_scope = o)
        def self.named_scope(name, body = nil)
          (@scopes ||= {})[name] = body
          define_singleton_method(name) { |*a| body.respond_to?(:call) ? body.call(*a) : body }
        end
        attr_accessor :attrs, :was, :changes, :new_rec, :updates
        def initialize(attrs = {}) = (@attrs = attrs.dup; @was = attrs.dup; @changes = []; @updates = [])
        def read_attribute(k) = @attrs[k.to_s]
        def write_attribute(k, v) = @attrs[k.to_s] = v
        def column_for_attribute(_) = Struct.new(:type).new(:integer)
        def changed = @changes
        def new_record? = @new_rec
        def valid? = true
        def update_attribute(k, v) = @updates << [k.to_s, v]
        def errors = (@errors ||= Struct.new(:list) { def add_to_base(m) = list << m; def add(f, k) = list << [f.to_s, k.to_s] }.new([]))
        def id = @attrs["id"]
        def method_missing(name, *args)
          n = name.to_s
          if n.end_with?("=") then @attrs[n.chomp("=")] = args.first
          elsif n.end_with?("_was") then @was[n.delete_suffix("_was")]
          else @attrs[n]
          end
        end
        def respond_to_missing?(*) = true
        def ==(other) = other.class == self.class && other.id == id
        alias eql? ==
        def hash = id.hash
      end; end
      $LOAD_PATH.unshift File.join(root, "test/legacy/ancestry")
      require "ancestry/has_ancestry"; require "ancestry/class_methods"; require "ancestry/instance_methods"; require "ancestry/exceptions"
      class Page; end; class Message; end; class Permission; end
      module Radiant; def self.config = $config; end
      load File.join(root, "legacy/app/models/group.rb")
      def Group.find(id) = $groups.fetch(id)
      out = { "declared" => $declared }
      out["order"] = Group.ordered_by_ancestry
      out["default_order"] = Group.instance_variable_get(:@default_scope)
      out["tree"] = input["ancestries"].map do |a|
        g = Group.new("id" => 3, "ancestry" => a)
        r = {}
        r["ancestor_ids"] = (g.ancestor_ids rescue "error")
        r["parent_id"] = (g.parent_id rescue "error")
        r["root_id"] = (g.root_id rescue "error")
        r["is_root"] = g.is_root?
        r["depth"] = (g.depth rescue "error")
        r["child_ancestry"] = g.child_ancestry
        begin
          g.send(:ancestry_exclude_self)
        rescue => e
          r["exclude_error"] = "#{e.class}: #{e.message}"
        end
        r["exclude_self"] = g.errors.list
        r["descendant_conditions"] = (g.descendant_conditions rescue "error")
        r
      end
      begin
        Group.new("id" => nil).tap { _1.new_rec = true }.child_ancestry
      rescue => e
        out["new_child"] = [e.class.name, e.message]
      end
      $groups = { 4 => Group.new("id" => 4, "ancestry" => "1/2"), 5 => Group.new("id" => 5, "ancestry" => nil) }
      out["parent="] = [4, 5, nil, ""].map do |pid|
        g = Group.new("id" => 9, "ancestry" => "7"); g.parent_id = pid; g.ancestry
      end
      out["moves"] = input["moves"].map do |was, now, descendants|
        g = Group.new("id" => 3, "ancestry" => was); g.ancestry = now; g.changes = ["ancestry"]
        ds = descendants.map { |a| Group.new("id" => 50, "ancestry" => a) }
        g.define_singleton_method(:descendants) { ds }
        g.update_descendants_with_new_ancestry
        ds.map { |d| d.updates }
      end
      nodes = input["tree_sorted"].map { |h| Group.new(h) }
      out["arranged"] = Group.arrange_nodes(nodes)
      flat = ->(tree) { tree.map { |g, kids| [g.id, flat.(kids)] } }
      out["arranged"] = flat.(out["arranged"])
      src = File.read(File.join(root, "legacy/app/helpers/reader_helper.rb"))[/^  def options_from_tree.*?^  end\n/m]
      helper = Object.new; helper.instance_eval(src)
      tree = Group.arrange_nodes(nodes)
      out["options"] = [nil, 1, 12, 10, 404].map { |ex| helper.options_from_tree(tree, :except => ex && nodes.find { _1.id == ex }) }
      out["positions"] = nodes.select { %w[1/12 1].include?(_1.ancestry.to_s) || _1.ancestry.nil? }.sort_by { |child, grandchildren| child.position.to_i }.map { [_1.id, _1.position.to_i] }
      viewer = Struct.new(:groups, :is_grouped?)
      out["visible"] = %w[public private grouped none other].map do |v|
        $config = { "reader.directory_visibility" => v }
        def Group.all = "all"
        def Group.none = "none"
        [nil, viewer.new([nodes.find { _1.id == 12 }], true), viewer.new([], false)].map do |who|
          got = Group.visible_to(who)
          got.is_a?(Array) ? got.map(&:id) : got
        end
      end
      out["slugs"] = input["names"].flat_map do |n|
        [nil, "", "kept"].map do |s|
          g = Group.new("name" => n, "slug" => s)
          begin
            g.send(:set_slug); g.slug
          rescue NoMethodError => e
            "error"
          end
        end
      end
      out["filenames"] = input["names"].map { |n| (Group.new("name" => n).filename rescue "error") }
      def Message.belonging_to(g) = Struct.new(:m) { def for_function(_) = [m].compact }.new($welcome)
      out["welcome"] = [[true, :msg], [true, nil], [false, :msg]].map do |activated, msg|
        $welcome = msg && Struct.new(:sent) { def deliver_to(r) = (self.sent = true) }.new(false)
        Group.new.send_welcome_to(Struct.new(:activated?).new(activated))
        $welcome ? $welcome.sent : nil
      end
      puts JSON.generate(out)
    RUBY
    moves = [["1", "2", ["1/3", "1/3/7", "1/3/7/8"]], ["1", nil, ["1/3", "1/3/7"]], [nil, "5", ["3", "3/9"]], [nil, "", ["3"]], ["1/2", "1", ["1/2/3/4"]]]
    out, err, status = Open3.capture3(RbConfig.ruby, "-e", script, ROOT,
                                      JSON.generate(ancestries: ANCESTRIES, moves:, tree_sorted: database_order(TREE), names: NAMES))
    assert status.success?, err
    [JSON.parse(out.force_encoding("UTF-8")), moves]
  end

  def results = @results ||= old

  def same(expected, actual, message) = expected.nil? ? assert_nil(actual, message) : assert_equal(expected, actual, message)

  # The order MySQL gives for the old ORDER BY: top level (null ancestry)
  # first, then ancestry as a string; equal ancestries in table order.
  def database_order(rows) = rows.each_with_index.sort_by { |r, i| [r["ancestry"].nil? ? 0 : 1, r["ancestry"].to_s, i] }.map(&:first)

  def test_declared_checks_match_the_error_order
    o, = results
    assert_equal [["validates_format_of", ["ancestry", { "with" => G::ANCESTRY_FORMAT.source, "allow_nil" => "true" }]],
                  ["validate", ["ancestry_exclude_self"]],
                  ["before_save", ["update_descendants_with_new_ancestry"]],
                  ["before_destroy", ["apply_orphan_strategy"]],
                  ["before_validation", ["set_slug"]],
                  ["validates_presence_of", ["name", "slug", { "allow_blank" => "false" }]],
                  ["validates_uniqueness_of", ["name", "slug"]]], o["declared"]
    assert_equal({ "order" => "(case when groups.ancestry is null then 0 else 1 end), groups.ancestry" }, o["order"])
    assert_equal({ "order" => "position ASC" }, o["default_order"])
  end

  def test_tree_matches_ancestry
    o, = results
    like = ->(value, pattern) { !value.nil? && value.match?(/\A#{Regexp.escape(pattern).gsub("%", ".*").gsub("_", ".")}\z/m) }
    ANCESTRIES.each_with_index do |a, i|
      old = o["tree"][i]
      assert_equal old["ancestor_ids"], G.ancestor_ids(a), a.inspect
      same(old["parent_id"], G.parent_id(a), a.inspect)
      assert_equal old["root_id"], G.root_id(3, a), a.inspect
      assert_equal old["is_root"], G.root?(a), a.inspect
      assert_equal old["depth"], G.depth(a), a.inspect
      assert_equal old["child_ancestry"], G.child_ancestry(3, a), a.inspect
      errors = G.errors(Group.new(id: 3, name: "N", slug: "n", ancestry: a), name_taken: false, slug_taken: false)
      assert_nil old["exclude_error"], a.inspect
      assert_equal old["exclude_self"], errors.select { _1.first == :base }.map { _1[1] }, a.inspect
      assert_equal !a.nil? && !a.match?(/\A[0-9]+(\/[0-9]+)*\Z/), errors.any? { _1.first == :ancestry }, a.inspect
      sql, pattern, equal = old["descendant_conditions"]
      assert_equal "groups.ancestry like ? or groups.ancestry = ?", sql
      ANCESTRIES.each do |other|
        assert_equal like.(other, pattern) || other == equal, G.descendant?(other, old["child_ancestry"]), "#{other.inspect} below #{a.inspect}"
      end
    end
    assert_equal ["Ancestry::AncestryException", "No child ancestry for new record. Save record before performing tree operations."], o["new_child"]
    error = assert_raises(ArgumentError) { G.child_ancestry(nil, "1") }
    assert_equal o["new_child"][1], error.message
  end

  def test_parents_and_moves_match_ancestry
    o, moves = results
    assert_equal o["parent="], [G.ancestry_under(4, "1/2"), G.ancestry_under(5, nil), G.ancestry_under(nil, nil), G.ancestry_under(nil, nil)]
    moves.each_with_index do |(was, now, descendants), i|
      expected = descendants.map do |d|
        [["ancestry", G.moved_ancestry(d, old_child_ancestry: G.child_ancestry(3, was), id: 3, new_ancestry: now)]]
      end
      assert_equal o["moves"][i], expected, "move #{i}"
    end
  end

  def test_arrange_and_menus_match_the_old_code
    o, = results
    groups = TREE.map { group(_1) }
    sorted = G.arrange(groups)
    flat = ->(tree) { tree.map { |g, kids| [g.id, flat.(kids)] } }
    assert_equal [1, 2, 10, 13, 12, 4, 3, 5, 14, 7, 8, 9, 6, 11], database_order(TREE).map { _1["id"] }
    # The old code was handed the groups in database order; the port sorts
    # them itself.
    assert_equal o["arranged"], flat.(sorted)
    assert_equal [[1, [[12, [[3, [[7, []]]], [5, []], [14, []]]], [4, [[8, [[9, []]]]]], [6, []]]], [2, []], [10, [[11, []]]], [13, []]], flat.(sorted)
    [nil, 1, 12, 10, 404].each_with_index do |ex, i|
      assert_equal o["options"][i], G.options_from_tree(sorted, except_id: ex), "except #{ex.inspect}"
    end
    # Ruby's sort_by doesn't keep ties in order, so the old views' order
    # within a tie was arbitrary; the port keeps ties in the given order.
    ported = G.by_position(groups.select { %w[1/12 1].include?(_1.ancestry.to_s) || _1.ancestry.nil? })
    assert_equal o["positions"].map(&:last), ported.map { _1.position.to_i }
    assert_equal o["positions"].map(&:first).sort, ported.map(&:id).sort
  end

  def test_visibility_matches_the_old_model
    o, = results
    viewers = [nil, [12], []]
    %w[public private grouped none other].each_with_index do |v, i|
      viewers.each_with_index do |ids, j|
        expected = { all: "all", none: "none", viewers_groups: ids }.fetch(G.directory(v, ids))
        assert_equal o["visible"][i][j], expected, "#{v}, viewer #{ids.inspect}"
        TREE.each do |t|
          old_sees = o["visible"][i][j] == "all" || (o["visible"][i][j].is_a?(Array) && o["visible"][i][j].include?(t["id"]))
          assert_equal old_sees, G.visible?(v, t["id"], ids)
        end
      end
    end
  end

  def test_slugs_and_filenames_match_the_old_model
    o, = results
    got = NAMES.flat_map do |n|
      [nil, "", "kept"].map do |s|
        n.nil? && s.nil? ? "error" : G.slug(slug: s, name: n)
      end
    end
    assert_equal o["slugs"], got
    assert_nil G.slug(slug: nil, name: nil), "the old model raised here; the checks now report it"
    assert_equal o["filenames"], NAMES.map { |n| n.nil? ? "error" : G.filename(Group.new(name: n)) }
  end

  def test_slugify
    assert_equal "waikato-branch", G.slugify("Waikato Branch")
    assert_equal "farm-forestry-and-trees", G.slugify("  Farm Forestry & Trees ")
    assert_equal "maori-land-trusts", G.slugify("Māori Land Trusts")
    assert_equal "hawkes-bay", G.slugify("Hawke's Bay")
    assert_equal "totara-group", G.slugify("Tōtara Group")
  end

  def test_welcome_matches_the_old_model
    o, = results
    msg = Object.new
    got = [[true, msg], [true, nil], [false, msg]].map { |a, m| m && (G.welcome(reader_activated: a, group_welcome_message: m) ? true : false) }
    assert_equal o["welcome"], got
  end

  def test_errors
    ok = Group.new(id: 3, name: "Waikato", slug: "waikato", ancestry: "1")
    check = ->(g, **o) { G.errors(g, name_taken: false, slug_taken: false, **o) }
    assert_equal [], check.(ok)
    assert_equal [], check.(ok.dup.tap { _1.ancestry = nil })
    assert_equal [[:ancestry, :invalid, {}]], check.(ok.dup.tap { _1.ancestry = "" })
    assert_equal [[:base, "Group cannot be a descendant of itself.", {}]], check.(ok.dup.tap { _1.ancestry = "1/3" })
    assert_equal [[:name, :blank, {}], [:slug, :blank, {}]], check.(ok.dup.tap { _1.name = " "; _1.slug = "" })
    assert_equal [[:name, :taken, {}], [:slug, :taken, {}]], check.(ok, name_taken: true, slug_taken: true)
    assert_equal [[:name, :taken, {}]], check.(ok, name_taken: true)
    assert_equal [[:slug, :taken, {}]], check.(ok, slug_taken: true)
    assert_equal [], check.(Group.new(id: nil, name: "New", slug: "new", ancestry: "3"))
  end

  def test_distinct
    a = Group.new(id: 1); b = Group.new(id: 2)
    assert_equal [a, b], G.distinct([a, b, Group.new(id: 1)])
  end
end
