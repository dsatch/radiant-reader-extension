require "test_helper"
require "json"
require "open3"
require "rbconfig"

class PermissionsTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  P = RadiantReader::Permissions
  Perm = Struct.new(:group_id, :permitted_type, :permitted_id)

  # Pages: id, parent id and class. Page 4 is an ArchivePage; page 6 has a
  # permission stored under its own class name, as the admin toggle made
  # them; page 7 has the same group twice.
  PAGES = [[1, nil, "Page"], [2, 1, "Page"], [3, 2, "Page"], [4, 1, "ArchivePage"], [5, 4, "Page"],
           [6, 1, "ArchivePage"], [7, 1, "Page"], [8, 3, "Page"]].freeze
  PERMISSIONS = [[10, "Page", 2], [11, "Page", 3], [12, "Page", 4], [10, "Page", 4], [13, "ArchivePage", 6],
                 [14, "Page", 7], [14, "Page", 7], [11, "Page", 8], [10, "Message", 2]].map { Perm.new(*_1) }.freeze
  # Readers: signed in?, groups, activated, admin.
  READERS = [[false, [], false, false], [true, [], true, false], [true, [10], true, false], [true, [11, 12], true, false],
             [true, [10], false, false], [true, [], true, true], [true, [14], true, false], [true, [13], true, false]].freeze

  def own_ids(id) = P.group_ids(PERMISSIONS, type: "Page", id:)
  def page(id) = PAGES.find { _1[0] == id }
  def ancestors(id)
    list = []
    parent = page(id)[1]
    while parent
      list << page(parent)
      parent = page(parent)[1]
    end
    list
  end
  def chain(id) = [id, *ancestors(id).map(&:first)].map { own_ids(_1) }
  def reader_ids(r) = r[0] ? r[1] : nil

  # Runs the old modules in a separate Ruby, with ActiveRecord stubbed, and
  # prints what each rule gives for each page and reader.
  def old
    script = <<~'RUBY'
      require "json"
      root = ARGV[0]; input = JSON.parse(ARGV[1])
      class Object; def blank? = respond_to?(:empty?) ? empty? : !self; def present? = !blank?; end
      class Class
        # Rails 2.3's alias_method_chain, which moves a ? ! or = to the end.
        def alias_method_chain(target, feature)
          aliased_target, punctuation = target.to_s.sub(/([?!=])$/, ""), $1
          alias_method "#{aliased_target}_without_#{feature}#{punctuation}", target
          alias_method target, "#{aliased_target}_with_#{feature}#{punctuation}"
        end
      end
      $permissions = input["permissions"].map { |g, t, i| { "group_id" => g, "permitted_type" => t, "permitted_id" => i } }
      Grp = Struct.new(:id) { def ==(o) = o.is_a?(Grp) && o.id == id; alias eql? ==; def hash = id.hash }
      module ActiveRecord; class Base
        def self.has_many(*) = nil
        def self.has_one(*) = nil
        def self.belongs_to(*) = nil
        def self.accepts_nested_attributes_for(*) = nil
        def self.table_name = "pages"
        def self.column_names = %w[id title]
        def self.named_scope(name, body = nil, &ext)
          define_singleton_method(name) { |*a| body.respond_to?(:call) ? body.call(*a) : body }
        end
        def self.base_class = self
      end; end
      class Group < ActiveRecord::Base
        def self.define_retrieval_methods(name) = ($retrieval = name)
        def self.find_these(ids) = ($found = ids).map { Grp.new(_1.to_i) }
        def self.attached_to(objects) = ($attached = objects.map { [_1.class.to_s, _1.id] }; :attached)
      end
      class Reader < ActiveRecord::Base
        def self.in_groups(groups) = [:in_groups, groups.map(&:id)]
        def self.scoped(o) = :all
      end
      load File.join(root, "legacy/lib/grouped_model.rb")
      ActiveRecord::Base.send :include, GroupedModel
      class Page < ActiveRecord::Base
        attr_accessor :id, :parent, :groups, :klass
        def initialize(id, parent, klass) = (@id, @parent, @klass = id, parent, klass)
        def group_ids = groups.map(&:id)
        def cache? = true
        def ancestors = parent ? [parent, *parent.ancestors] : []
      end
      class ArchivePage < Page; end
      Page.has_groups
      load File.join(root, "legacy/lib/grouped_page.rb")
      Page.send :include, GroupedPage
      pages = {}
      input["pages"].each do |id, parent, klass|
        pages[id] = Object.const_get(klass).new(id, pages[parent], klass)
        # The groups association reads permissions by base class: Page.
        pages[id].groups = $permissions.select { _1["permitted_type"] == "Page" && _1["permitted_id"] == id }.map { Grp.new(_1["group_id"]) }
      end
      RdrS = Struct.new(:groups, :activated?, :is_admin?) { def is_grouped? = groups.any?; def group_ids = groups.map(&:id) }
      readers = input["readers"].map { |signed_in, ids, act, admin| signed_in ? RdrS.new(ids.map { Grp.new(_1) }, act, admin) : nil }
      module ReaderError; class AccessDenied < StandardError; end; class LoginRequired < StandardError; end; class ActivationRequired < StandardError; end; end
      class Controller
        def self.rescue_from(*) = nil
        attr_accessor :current_reader, :page
        def find_page(path) = page
        def t(k) = k
      end
      load File.join(root, "legacy/lib/site_controller_extensions.rb")
      Controller.send :include, SiteControllerExtensions
      out = { "retrieval" => $retrieval, "pages" => {} }
      pages.each do |id, pg|
        r = {}
        r["visible"] = readers.map { pg.visible_to?(_1) }
        r["access"] = readers.map do |rd|
          c = Controller.new; c.current_reader = rd; c.page = pg
          begin
            c.find_page("/x"); "ok"
          rescue ReaderError::LoginRequired then "login_required"
          rescue ReaderError::ActivationRequired then "activation_required"
          rescue ReaderError::AccessDenied then "access_denied"
          end
        end
        r["listed"] = readers.map { Page.visible_to(_1)[:conditions] }
        r["restricted"] = pg.restricted?
        r["reader_visible"] = pg.reader_visible?
        r["cache"] = pg.cache?
        r["group"] = pg.group&.id
        r["permitted_readers"] = pg.permitted_readers
        r["group_ids"] = pg.group_ids
        r["inherited_group_ids"] = pg.inherited_group_ids
        r["group_id_list"] = pg.group_id_list
        $attached = nil; r["inherited_groups"] = pg.inherited_groups; r["attached_objects"] = $attached
        r["permit"] = [10, 14, 99].map { |g| p2 = pg.dup; p2.groups = pg.groups.dup; p2.permit(Grp.new(g)); p2.groups.map(&:id) }
        out["pages"][id] = r
      end
      # Second pass: each page given all its groups with its ancestors'
      # (the old group_ids), then the old checks run again. This is the rule
      # Dean chose: pages inherit.
      inherited = pages.transform_values { |pg| pg.group_ids.map { Grp.new(_1) } }
      pages.each { |id, pg| pg.groups = inherited[id] }
      out["inherited"] = pages.to_h do |id, pg|
        access = readers.map do |rd|
          c = Controller.new; c.current_reader = rd; c.page = pg
          begin
            c.find_page("/x"); "ok"
          rescue ReaderError::LoginRequired then "login_required"
          rescue ReaderError::ActivationRequired then "activation_required"
          rescue ReaderError::AccessDenied then "access_denied"
          end
        end
        [id, { "groups" => pg.groups.map(&:id), "visible" => readers.map { pg.visible_to?(_1) }, "access" => access,
               "listed" => readers.map { Page.visible_to(_1)[:conditions] },
               "restricted" => pg.restricted?, "reader_visible" => pg.reader_visible?, "cache" => pg.cache? }]
      end
      p = pages[1]; p.group_id_list = "10, 12,13"; out["parsed"] = $found; p.group_id_list = ""; out["parsed_empty"] = $found
      load File.join(root, "legacy/app/models/permission.rb")
      out["for"] = [pages[2], pages[4]].map { Permission.for(_1)[:conditions] }
      puts JSON.generate(out)
    RUBY
    out, err, status = Open3.capture3(RbConfig.ruby, "-e", script, ROOT,
                                      JSON.generate(pages: PAGES, permissions: PERMISSIONS.map(&:to_a), readers: READERS))
    assert status.success?, err
    JSON.parse(out)
  end

  def results = @results ||= old

  def test_access_matches_the_old_code
    o = results
    PAGES.each do |id, _, _|
      old = o["pages"][id.to_s]
      ids = own_ids(id)
      READERS.each_with_index do |r, i|
        assert_equal old["visible"][i], P.visible?(ids, reader_ids(r), admin: r[3]), "page #{id}, reader #{i}"
        assert_equal old["access"][i], P.page_access([ids], reader_ids(r), activated: r[2], admin: r[3]).to_s, "page #{id}, reader #{i} (own groups)"
      end
      assert_equal old["restricted"], P.restricted?(ids)
      assert_equal old["reader_visible"], P.reader_visible?(ids)
      assert_equal old["cache"], P.cache?(true, ids)
      old["group"].nil? ? assert_nil(P.single_group_id(ids), "page #{id}") : assert_equal(old["group"], P.single_group_id(ids), "page #{id}")
      assert_equal old["permitted_readers"], (x = P.permitted_readers(ids)) == :all ? "all" : [x[0].to_s, x[1]]
      assert_equal old["group_id_list"], P.group_id_list(ids)
      assert_equal old["permit"], [10, 14, 99].map { P.permit(ids, _1) }
    end
  end

  # The visible_to lists, from the old SQL: a page is listed when one of
  # its LEFT JOINed permission rows meets the conditions.
  def test_lists_match_the_old_sql
    o = results
    PAGES.each do |id, _, _|
      rows = PERMISSIONS.select { _1.permitted_type == "Page" && _1.permitted_id == id }.map(&:group_id)
      rows = [nil] if rows.empty?
      READERS.each_with_index do |r, i|
        conditions = o["pages"][id.to_s]["listed"][i]
        sql, *binds = Array(conditions)
        old_listed = rows.any? do |g|
          g.nil? || (sql.include?("IN(") && binds.include?(g))
        end
        assert_equal old_listed, P.listed?(own_ids(id), reader_ids(r)), "page #{id}, reader #{i}: #{conditions}"
      end
    end
  end

  def test_inheritance_matches_the_old_code
    o = results
    PAGES.each do |id, _, _|
      old = o["pages"][id.to_s]
      assert_equal old["group_ids"], P.page_group_ids(chain(id)), "page #{id}"
      assert_equal old["inherited_group_ids"], P.inherited_group_ids(chain(id)), "page #{id}"
      ancestor_records = ancestors(id).map { [_1[2], _1[0]] }
      if ancestor_records.empty?
        assert_equal [], old["inherited_groups"]
        assert_equal [], P.inherited_groups(PERMISSIONS, ancestor_records)
      else
        assert_equal ancestor_records, old["attached_objects"], "page #{id} asks attached_to about its ancestors by class name"
      end
    end
  end

  # Group.attached_to and Permission.for, from the old SQL: a permission
  # matches on the type and id the old code bound, its own class name.
  def test_type_lookups_match_the_old_sql
    o = results
    assert_equal "Page", o["retrieval"]
    assert_equal [{ "permitted_id" => 2, "permitted_type" => "Page" }, { "permitted_id" => 4, "permitted_type" => "ArchivePage" }], o["for"]
    group_sql = File.read(File.join(ROOT, "legacy/app/models/group.rb"))
    assert_includes group_sql, 'binds = objects.map{|o| [o.class.to_s, o.id]}.flatten'
    # Page 5 sits under ArchivePage 4, whose permissions are stored as
    # Page: attached_to finds nothing there.
    assert_equal [], P.attached_group_ids(PERMISSIONS, [["Page", 1], ["ArchivePage", 4]])
    assert_equal [10], P.attached_group_ids(PERMISSIONS, [["Page", 2], ["Page", 1]])
    assert_equal [10, 11], P.attached_group_ids(PERMISSIONS, [["Page", 3], ["Page", 2]])
    assert_equal [13], P.attached_group_ids(PERMISSIONS, [["ArchivePage", 6]])
    # The toggle finds page 6's ArchivePage permission, though its groups
    # don't include it.
    assert_equal PERMISSIONS[4], P.permission_for(PERMISSIONS, 13, "ArchivePage", 6)
    assert_nil P.permission_for(PERMISSIONS, 12, "ArchivePage", 4)
    assert_equal [], own_ids(6)
    assert_equal [12, 10], own_ids(4)
  end

  def test_nobody_signed_in_is_never_an_admin
    refute P.visible?([10], nil, admin: true)
    assert_equal :login_required, P.page_access([10], nil, activated: true, admin: true)
  end

  def test_inherited_group_flags
    assert P.inherited_group?([10, 11], 10)
    refute P.inherited_group?([10, 11], 12)
    assert P.group_inherited?([10, 11], [11], 10)
    refute P.group_inherited?([10, 11], [10], 10)
  end

  def test_group_id_list_matches_the_old_code
    o = results
    assert_equal o["parsed"], P.parse_group_id_list("10, 12,13")
    assert_equal o["parsed_empty"], P.parse_group_id_list("")
  end

  # Pages inherit (Dean, 16 Dec 2026): the page checks match the old
  # checks run on each page's groups with its ancestors', except that a
  # reader must also be in a group at every level that has groups (Dean,
  # 20 Dec 2026): each level's groups, the page's own or a page's above.
  def passes_every_level?(chain, ids) = chain.reject(&:empty?).all? { |level| (ids || []).intersect?(level) }

  def test_pages_inherit_their_ancestors_groups
    o = results
    PAGES.each do |id, _, _|
      old = o["inherited"][id.to_s]
      c = chain(id)
      assert_equal old["groups"], P.page_group_ids(c), "page #{id}"
      READERS.each_with_index do |r, i|
        ids = reader_ids(r)
        every = r[3] || passes_every_level?(c, ids)
        assert_equal old["visible"][i] && every, P.page_visible?(c, ids, admin: r[3]), "page #{id}, reader #{i}"
        access = old["access"][i] == "ok" && !every ? "access_denied" : old["access"][i]
        assert_equal access, P.page_access(c, ids, activated: r[2], admin: r[3]).to_s, "page #{id}, reader #{i}"
        sql, *binds = Array(old["listed"][i])
        rows = old["groups"].empty? ? [nil] : old["groups"]
        listed = rows.any? { |g| g.nil? || (sql.include?("IN(") && binds.include?(g)) } && passes_every_level?(c, ids)
        assert_equal listed, P.page_listed?(c, ids), "page #{id}, reader #{i}"
      end
      assert_equal old["restricted"], P.page_restricted?(c)
      assert_equal old["reader_visible"], P.page_reader_visible?(c)
      assert_equal old["cache"], P.page_cache?(true, c)
    end
    # Page 5, under ArchivePage 4 (groups 12 and 10), was public; now only
    # those groups' members, and admins, may see it.
    assert_equal :login_required, P.page_access(chain(5), nil)
    assert_equal :access_denied, P.page_access(chain(5), [14], activated: true)
    assert_equal :ok, P.page_access(chain(5), [12], activated: true)
    assert_equal :ok, P.page_access(chain(5), [], activated: true, admin: true)
    # Page 3 has its own group 11 below page 2's group 10, like a Council
    # page below a members-only page: only readers in both may see it.
    assert_equal :access_denied, P.page_access(chain(3), [10], activated: true)
    assert_equal :access_denied, P.page_access(chain(3), [11], activated: true)
    assert_equal :ok, P.page_access(chain(3), [10, 11], activated: true)
    assert_equal [11], P.page_missing_group_ids(chain(3), [10])
    assert_equal [11, 10], P.page_missing_group_ids(chain(3), [])
    # Page 8, below page 3, has 11 too: no group of its own to add.
    assert_equal :access_denied, P.page_access(chain(8), [11], activated: true)
    assert_equal :ok, P.page_access(chain(8), [10, 11], activated: true)
    # A top-level page with no groups stays public.
    assert_equal :ok, P.page_access(chain(1), nil)
  end
end
