require "test_helper"
require "json"
require "open3"
require "rbconfig"

class AccountsTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  A = RadiantReader::Accounts

  Reader = Struct.new(:id, :name, :forename, :surname, :nickname, :email, :phone, :mobile, :post_line1, :post_line2,
                      :post_city, :post_province, :postcode, :post_country, :password, :password_confirmation,
                      :activated_at, :group_ids, keyword_init: true)

  # Each case is a reader's columns. Covers nicknames, missing and long
  # names, passwords, and addresses across the countries snail formats.
  COUNTRIES = [nil, "", "New Zealand", "USA", "Australia", "Japan", "Netherlands", "Italy", "Syria", "United Arab Emirates",
               "Czech Republic", "Latvia", "Ireland", "Brazil", "Atlantis", "new zealand", "Hong Kong", "usa"].freeze
  def self.cases
    COUNTRIES.each_with_index.map do |country, i|
      { "id" => i + 1, "name" => [nil, "Jo Bloggs", "  Mary  Anne Smith ", "x" * 101, ""][i % 5],
        "forename" => [nil, "Jo", "Mary", "", "Kiri"][(i + 1) % 5], "surname" => [nil, "Bloggs", "Smith", "Te Ao", ""][(i + 2) % 5],
        "nickname" => [nil, "", "jb", " ", "\u00A0", "\t\n", "\u0000"][i % 7], "email" => ["jo@example.nz", "bad@", "\"quoted\"@x.org", nil, "a.b@[1.2.3.4]", "no at", "jö@example.nz"][i % 7],
        "phone" => "07 555 #{i}", "mobile" => (i.even? ? "021 #{i}" : nil),
        "post_line1" => ["12 Pine Road", nil, "", "PO Box 9"][i % 4], "post_line2" => [nil, "RD 2", ""][i % 3],
        "post_city" => ["Taupo", "Tōkyō", nil, ""][i % 4], "post_province" => ["Waikato", nil][i % 2], "postcode" => ["3378", nil][i % 2],
        "post_country" => country, "password" => [nil, "abcd", "abcde", "secret1"][i % 4],
        "password_confirmation" => [nil, "abcd", "different", "secret1"][(i + 1) % 4] }
    end
  end
  CASES = cases.freeze

  def reader(c) = Reader.new(**c.transform_keys(&:to_sym).merge(group_ids: [], activated_at: nil))

  # Runs the old Reader model in a separate Ruby, with ActiveRecord,
  # authlogic and Radiant stubbed and the real snail 0.5.7, and prints what
  # each rule gives for each case.
  def old
    script = <<~'RUBY'
      require "json"; require "csv"
      root = ARGV[0]; input = JSON.parse(ARGV[1].dup.force_encoding("UTF-8"))
      $LOAD_PATH.unshift File.join(root, "test/legacy/snail")
      module ActiveSupportStub; end
      class String; def html_safe = self; end
      $LOADED_FEATURES << "active_support/core_ext/string/output_safety.rb" << "authlogic.rb" << "vcard.rb"
      FasterCSV = CSV
      # Active Support's blank? and present?, as activesupport 2.3.18 defines them.
      class Object; def blank? = respond_to?(:empty?) ? empty? : !self; def present? = !blank?; end
      class String; def blank? = self !~ /\S/; end
      module I18n; def self.t(key) = "H:#{key.split(".").last}"; end
      module Radiant; def self.config = $config; Config = {}; end
      class Page; def self.current_site = nil; end
      class Class
        # Rails 2.3's cattr_accessor: reads and writes the @@ class variable.
        def cattr_accessor(*names)
          names.each do |n|
            var = :"@@#{n}"
            class_variable_set(var, nil) unless class_variable_defined?(var)
            define_singleton_method(n) { class_variable_get(var) }
            define_singleton_method(:"#{n}=") { |v| class_variable_set(var, v) }
            define_method(n) { self.class.class_variable_get(var) }
          end
        end
      end
      module ActiveRecord; class Base
        def self.method_missing(name, *args, &block) = nil
        def self.respond_to_missing?(*) = true
        def self.named_scope(name, body = nil)
          define_singleton_method(name) { |*a| body.respond_to?(:call) ? body.call(*a) : [name.to_s, *a] }
        end
        def self.all = "all"
        attr_accessor :attrs, :changes, :new_rec, :saved
        def initialize(attrs = {}) = (@attrs = attrs; @changes = [])
        def method_missing(name, *args)
          n = name.to_s
          if n.end_with?("=") then @attrs[n.chomp("=")] = args.first
          elsif n.end_with?("_changed?") then @changes.include?(n.delete_suffix("_changed?"))
          elsif n.end_with?("?") then !@attrs[n.chomp("?")].blank?
          else @attrs[n]
          end
        end
        def respond_to_missing?(*) = true
        def changed = @changes
        def attributes = @attrs
        def new_record? = @new_rec
        def save(*) = @saved = true
        def id = @attrs["id"]
      end; end
      src = File.read(File.join(root, "legacy/lib/rfc822.rb")).sub("nil, 'n'", "Regexp::NOENCODING")
      eval(src)
      load File.join(root, "legacy/app/models/reader.rb")
      class Group; end
      class User; def self.find_by_email(e) = $users[e]; end
      def Reader.find_by_email(e) = $readers[e]
      out = {}
      out["names"] = input["cases"].map do |c|
        input["changes"].map do |ch|
          r = Reader.new(c.slice("name", "forename", "surname")); r.changes = ch
          r.send(:combine_names); [r.name, r.forename, r.surname]
        end
      end
      out["each"] = input["cases"].map do |c|
        r = Reader.new(c.dup)
        email = begin
          c["email"].to_s =~ Reader::RFC822_valid ? true : false
        rescue => e
          e.class.name
        end
        { "preferred" => [r.preferred_name, r.preferred_informal_name], "postal?" => r.postal_address?,
          "address" => r.postal_address.to_s, "html" => r.postal_address.to_html, "filename" => (r.filename rescue "error"),
          "email_ok" => email,
          "keeping" => [[true, false], [false, false], [false, true]].map { |nr, ch| r.new_rec = nr; r.changes = ch ? ["password"] : []; r.send(:existing_reader_keeping_password?) } }
      end
      $users = { "author@x.nz" => :author }; $readers = { "taken@x.nz" => :other, "mine@x.nz" => :me }
      out["in_use"] = input["emails"].map do |e, own_user, own|
        r = Reader.new("email" => e); r.define_singleton_method(:user) { own_user&.to_sym }
        $readers["mine@x.nz"] = own ? r : :someone_else
        errs = []; r.define_singleton_method(:errors) { o = Object.new; o.define_singleton_method(:add) { |f, k| errs << [f.to_s, k.to_s] }; o }
        r.send(:email_must_not_be_in_use); errs
      end
      out["visible"] = %w[public private grouped none other].map do |v|
        $config = { "reader.directory_visibility" => v }
        [nil, Struct.new(:group_ids).new([3, 4])].map do |viewer|
          got = Reader.visible_to(viewer)
          # in_groups gives SQL options; keep the group ids it binds.
          got.is_a?(Hash) ? ["in_groups", got[:conditions][1..], got[:conditions][0]] : got
        end
      end
      out["search"] = [["name email", "jo"], ["forename surname nickname", "a%b"], ["", "x"]].map { |cols, q| Radiant::Config["reader.searchable_columns"] = cols; Reader.search(q) }
      user = Struct.new(:id, :name, :email, :created_at, :password, :password_confirmation, :notes, :salt).new(7, "Jo", "j@x.nz", "2020-01-01", "HASH", nil, "n", "SALT")
      fresh = Reader.new({}); fresh.new_rec = true; fresh.attrs["created_at"] = "2020-01-02"
      Reader.define_singleton_method(:find_or_create_by_user_id) { |_| fresh }
      Reader.for_user(user)
      out["for_user"] = fresh.attrs
      out["user_updates"] = [[%w[name notes forename], false], [%w[email crypted_password], true], [[], false]].map do |changed, crypted|
        u = Object.new; got = nil; u.define_singleton_method(:update_with) { |a| got = a }
        r = Reader.new("name" => "N", "email" => "e@x", "notes" => "n", "forename" => "F", "password" => "pw")
        r.define_singleton_method(:user) { u }; r.changes = changed + (crypted ? ["crypted_password"] : [])
        r.send(:update_user); got
      end
      out["csv"] = Reader.csv_for(input["cases"].first(4).map { Reader.new(_1.dup) })
      out["can_see"] = [[[1, 2], []], [[1, 2], [2]], [[1], [3]], [[], [3]]].map do |mine, its|
        r = Reader.new; r.define_singleton_method(:groups) { mine }; r.can_see?(Struct.new(:groups).new(its))
      end
      puts JSON.generate(out)
    RUBY
    changes = [[], ["forename"], ["surname"], ["name"], ["name", "surname"]]
    emails = [["author@x.nz", nil, false], ["author@x.nz", "author", false], ["taken@x.nz", nil, false], ["mine@x.nz", nil, true], ["new@x.nz", nil, false]]
    out, err, status = Open3.capture3(RbConfig.ruby, "-e", script, ROOT, JSON.generate(cases: CASES, changes:, emails:))
    assert status.success?, err
    [JSON.parse(out.force_encoding("UTF-8")), changes, emails]
  end

  def results = @results ||= old

  def test_names_match_the_old_model
    o, changes = results
    CASES.each_with_index do |c, i|
      changes.each_with_index do |ch, j|
        assert_equal o["names"][i][j], A.combine_names(name: c["name"], forename: c["forename"], surname: c["surname"], changed: ch),
                     "case #{i}, changed #{ch}"
      end
    end
  end

  def test_each_reader_matches_the_old_model
    o, = results
    CASES.each_with_index do |c, i|
      r = reader(c)
      old = o["each"][i]
      assert_equal old["preferred"], [A.preferred_name(r), A.preferred_informal_name(r)], "case #{i}"
      assert_equal old["postal?"], A.postal_address?(r), "case #{i}"
      assert_equal old["address"], A.postal_address(r).to_s, "case #{i}"
      assert_equal old["html"], A.postal_address(r).to_html, "case #{i}"
      assert_equal old["filename"], (r.name ? A.filename(r) : "error"), "case #{i}"
      assert_equal old["keeping"], [[true, false], [false, false], [false, true]].map { |nr, ch| !(nr || ch) }, "case #{i}"
      if old["email_ok"].is_a?(String)
        # The old pattern raised on a non-ASCII address (an error page on
        # saving); it's now accepted when it's otherwise valid.
        assert_equal "Encoding::CompatibilityError", old["email_ok"]
        @raised = true
        assert A.valid_email?(c["email"]), c["email"]
      else
        assert_equal old["email_ok"], A.valid_email?(c["email"]), "case #{i}: #{c["email"]}"
      end
    end
    assert @raised, "a case covers a non-ASCII address"
  end

  def test_email_in_use_matches_the_old_model
    o, _, emails = results
    users = { "author@x.nz" => :author }
    readers = { "taken@x.nz" => :other, "mine@x.nz" => :me }
    emails.each_with_index do |(e, own_user, own), i|
      r = Reader.new(email: e, name: "A B", forename: "A", surname: "B", password: "secret", password_confirmation: "secret")
      errs = A.errors(r, new_record: false, password_changed: false, nickname_taken: false, email_user: users[e],
                         email_reader: (e == "mine@x.nz" && own) ? r : readers[e], own_user: own_user&.to_sym, own: r)
      assert_equal o["in_use"][i], errs.select { _1.first == :email }.map { |f, k| [f.to_s, k.to_s] }, e
    end
  end

  def test_directory_and_search_match_the_old_model
    o, = results
    viewer = Struct.new(:group_ids).new([3, 4])
    expected = { :all => "all", :none => ["none"] }
    %w[public private grouped none other].each_with_index do |v, i|
      [nil, viewer].each_with_index do |who, j|
        got = A.directory(v, who)
        got = got.is_a?(Array) ? ["in_groups", got[1], "mm.group_id IN (?,?)"] : expected.fetch(got)
        assert_equal o["visible"][i][j], got, "#{v}, #{who ? "signed in" : "signed out"}"
      end
    end
    [["name email", "jo"], ["forename surname nickname", "a%b"], ["", "x"]].each_with_index do |(cols, q), i|
      assert_equal o["search"][i]["conditions"], A.search_conditions(cols, q)
    end
  end

  def test_admin_users_match_the_old_model
    o, = results
    user = Struct.new(:name, :email, :created_at, :password, :password_confirmation, :notes, :salt).new("Jo", "j@x.nz", "2020-01-01", "HASH", nil, "n", "SALT")
    assert_equal o["for_user"], A.attributes_from_user(user)
    attrs = { "name" => "N", "email" => "e@x", "notes" => "n", "forename" => "F", "password" => "pw" }
    [[%w[name notes forename], false], [%w[email crypted_password], true], [[], false]].each_with_index do |(changed, crypted), i|
      got = A.user_updates(changed: changed + (crypted ? ["crypted_password"] : []), attributes: attrs,
                           crypted_password_changed: crypted, password: "pw")
      got.empty? ? assert_nil(o["user_updates"][i]) : assert_equal(o["user_updates"][i], got)
    end
    assert_equal({}, A.user_updates(changed: ["name"], attributes: attrs, crypted_password_changed: true, password: "pw", from_user: true))
  end

  def test_csv_and_can_see_match_the_old_model
    o, = results
    assert_equal o["csv"], A.csv(CASES.first(4).map { reader(_1) }, header: ->(c) { "H:#{c}" })
    [[[1, 2], []], [[1, 2], [2]], [[1], [3]], [[], [3]]].each_with_index do |(mine, its), i|
      assert_equal o["can_see"][i], A.can_see?(mine, its)
    end
  end

  # The other checks, which ran in Rails 2.3's validations, from their
  # documented rules: presence, nickname uniqueness unless blank, at most
  # 100 characters (a missing name counts as too long too), and a password
  # of at least 5 characters that matches its confirmation, checked on a
  # new reader or when the password changes.
  def test_validation
    ok = Reader.new(name: "Jo Bloggs", forename: "Jo", surname: "Bloggs", email: "jo@example.nz", password: "secret", password_confirmation: "secret")
    check = ->(r, **o) { A.errors(r, new_record: true, password_changed: false, nickname_taken: false, email_user: nil, email_reader: nil, own_user: nil, own: r, **o) }
    assert_equal [], check.(ok)
    missing = ok.dup.tap { _1.name = nil; _1.email = "" }
    assert_equal [[:name, :blank, {}], [:email, :blank, {}], [:name, :too_long, { count: 100 }], [:email, :invalid, {}]], check.(missing)
    assert_equal [[:surname, :too_long, { count: 100 }]], check.(ok.dup.tap { _1.surname = "x" * 101 })
    assert_equal [[:surname, :blank, {}]], check.(ok.dup.tap { _1.surname = " " })
    assert_equal [], check.(ok.dup.tap { _1.surname = "x" * 100 })
    assert_equal [[:nickname, :taken, {}]], check.(ok.dup.tap { _1.nickname = "jb" }, nickname_taken: true)
    assert_equal [], check.(ok.dup.tap { _1.nickname = " " }, nickname_taken: true)
    assert_equal [[:password, :too_short, { count: 5 }], [:password, :confirmation, {}]], check.(ok.dup.tap { _1.password = "abcd" })
    assert_equal [[:password, :too_short, { count: 5 }]], check.(ok.dup.tap { _1.password = nil; _1.password_confirmation = nil })
    assert_equal [], check.(ok.dup.tap { _1.password = nil }, new_record: false), "an existing reader keeping their password"
    assert_equal [[:password, :too_short, { count: 5 }]], check.(ok.dup.tap { _1.password = "abc"; _1.password_confirmation = "abc" }, new_record: false, password_changed: true)
  end

  def test_non_ascii_email_addresses
    assert A.valid_email?("jö@example.nz")
    assert A.valid_email?("kiri@whānau.nz")
    assert A.valid_email?("\"Tōkyō office\"@example.jp")
    refute A.valid_email?("jö@")
    refute A.valid_email?("j ö@example.nz")
    refute A.valid_email?("j\xFF@example.nz".b), "not valid UTF-8"
  end

  # The old extension's own pattern (legacy/, not in the gem) against ours,
  # on every address of up to four of the characters that matter, and every
  # byte in every place. It was ASCII only, so only those are compared.
  def test_email_addresses_are_judged_as_before
    old = Module.new
    old.module_eval(File.read(File.join(ROOT, "legacy/lib/rfc822.rb")).sub("nil, 'n'", "Regexp::NOENCODING"))
    pattern = old::RFC822::RFC822_valid
    characters = ["a", " ", "\r", "\0", ".", "@", '"', "\\", "[", "]", "(", "\x7F"]
    addresses = (0..4).flat_map { |size| characters.repeated_permutation(size).map(&:join) }
    addresses += ["a%s@b.c", "a@b%sc", '"%s"@b.c', '"\\%s"@b.c', "a@[%s]", "a@[\\%s]"].product((0..127).to_a).map { |form, byte| form.sub("%s") { byte.chr } }
    assert_empty addresses.reject { |address| pattern.match?(address) == A.valid_email?(address) }
    assert_operator addresses.count { A.valid_email?(_1) }, :>, 400
  end

  def test_activation
    assert A.inactive?(Reader.new(activated_at: nil))
    assert A.activated?(Reader.new(activated_at: Time.now))
    assert_equal Time.utc(2027, 1, 1, 0), A.activation_time(Time.new(2027, 1, 1, 13, 0, 0, "+13:00"))
  end

  def test_visible_to
    me = Reader.new(id: 1)
    assert A.visible_to?(me, me, in_directory: false)
    refute A.visible_to?(me, nil, in_directory: false)
    assert A.visible_to?(me, Reader.new(id: 2), in_directory: true)
  end
end
