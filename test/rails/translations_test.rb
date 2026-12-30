require "rails/test_helper"
require_relative "../support/reader_pages"

module RadiantReader
  # Every reader page, in English and Dutch, with each translation of the
  # reader's that it uses. (Radiant has no Dutch of its own yet, and offers
  # admin users none, so the admin pages are checked in English.)
  class TranslationsTest < ActionDispatch::IntegrationTest
    include ReaderPages

    READER_PAGES = %w[/account/login /account/register /account/password_reset/new /account/sign_in_code/new
                      /account /account/preferences /account/edit_profile /directory /directory/profile
                      /directory/groups].freeze # (there was never a messages index page)

    setup do
      { "reader.allow_registration?" => true, "reader.show_dobs?" => true, "reader.directory_visibility" => "private" }
        .each { |key, value| Radiant::Config[key] = value }
      @group = Group.create!(name: "Tree Growers")
      @ann.update!(groups: [@group])
    end

    # Radiant shows English where a language lacks a word (radiant/radiant#486),
    # which would hide a missing one here, so the test turns that off.
    setup do
      @fallbacks = I18n.fallbacks
      I18n.fallbacks = I18n::Locale::Fallbacks.new
    end

    teardown do
      I18n.fallbacks = @fallbacks
      I18n.locale = I18n.default_locale
    end

    # The reader's missing words, also where a page title-cases the notice
    # ("Translation Missing: Nl.Reader Extension.You").
    def missing(_page) = response.body.scan(%r{translation missing: \w+\.((?:reader[_ ]extension|activerecord)[\w./ ]*)}i).flatten.uniq

    %w[en nl].each do |locale|
      test "the reader's pages in #{locale}" do
        Radiant::Config["default_locale"] = locale
        pages = READER_PAGES + ["/directory/readers/#{@ann.id}", "/directory/groups/#{@group.id}"]
        signed_out = pages.first(4)
        signed_out.each do |page|
          get page
          assert_response :success, page
          assert_empty missing(page), page
        end
        sign_in
        (pages - signed_out).each do |page|
          get page
          assert_response :success, page
          assert_empty missing(page), page
        end
      end
    end

    test "the admin pages in English" do
      User.create!(name: "Admin", login: "admin", email: "admin@example.nz", password: "password",
                   password_confirmation: "password", admin: true)
      post "/admin/login", params: { username_or_email: "admin", password: "password" }
      ["/admin/readers", "/admin/readers/new", "/admin/readers/#{@ann.id}/edit"].each do |page|
        get page
        assert_response :success, page
        assert_empty missing(page), page
      end
    end

    test "the date of birth field has Dutch month names (from rails-i18n), day first as the profile form asks" do
      Radiant::Config["default_locale"] = "nl"
      sign_in
      get "/account/edit_profile"
      assert_select "select#reader_dob_3i + select#reader_dob_2i option[value='3']", "maart"
    end

    test "the readers' CSV has the old headings" do
      assert_equal "Forename", Reader.csv_for([@ann]).lines.first.split(",").find { _1 == "Forename" }
      assert_no_match(/translation missing/i, Reader.csv_for([@ann]))
    end
  end
end

module RadiantReader
  # With Radiant's fallbacks on, as on a site, a word the reader's Dutch
  # lacks shows in English.
  class TranslationFallbackTest < ActionDispatch::IntegrationTest
    test "a missing Dutch word shows in English" do
      I18n.backend.store_translations(:en, reader_extension: { only_in_english: "Only in English" })
      assert_equal "Only in English", I18n.with_locale(:nl) { I18n.t("reader_extension.only_in_english") }
    end
  end
end
