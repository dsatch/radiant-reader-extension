require "rails/test_helper"
require_relative "../support/reader_pages"

module RadiantReader
  # Readers in Radiant's admin: the list, new and edit pages, each rendered
  # with the new ERB views and with copies of the old Haml views, and the
  # two compared; then what the pages do.
  class AdminReadersTest < ActionDispatch::IntegrationTest
    include ReaderPages

    setup do
      @admin = User.create!(name: "Admin", login: "admin", email: "admin@example.nz", password: "password",
                            password_confirmation: "password", admin: true)
      @growers = Group.create!(name: "Tree Growers")
      @north = Group.create!(name: "Northland", parent: @growers)
      @ann.update!(groups: [@growers, @north], notes: "Pays by cheque", description: "I grow *kauri* & totara.")
      @bo.update!(disabled: true, trusted: false)
    end

    def admin_sign_in(login = "admin")
      post "/admin/login", params: { username_or_email: login, password: "password" }
      follow_redirect! # the signed-in user's own reader account is made on their first page
    end

    def jpeg
      path = File.join(Dir.mktmpdir, "photo.jpg")
      Vips::Image.black(300, 200).add(90).cast(:uchar).jpegsave(path)
      Rack::Test::UploadedFile.new(path, "image/jpeg")
    end

    # The readers list without its search form, which is new (Dean, 27
    # December 2026).
    def without_search((status, body)) = [status, body.sub(%r{(<div id="index_search_bar">).*?</form>}m, '\\1')]

    # The pages, both ways.

    test "the readers list is the same as before" do
      Radiant::Config["reader.show_descriptions?"] = true
      assert_same_page(*both_ways {
        admin_sign_in
        get "/admin/readers"
      }.map { without_search(_1) })
      assert_select "tr.disabled td.name.inactive a.untrusted", "Bo Li"
      assert_select "a.group_link span.group_tag.northland", "Northland"
      assert_select "head style", /\.group_tag\.northland \{ background-color: #[0-9a-f]{6}; \}/
      assert_select "td.reader_description", text: "I grow kauri & totara." # textile, then tags taken out
      assert_select "a[data-turbo-method=delete][data-turbo-confirm*='annie']"
    end

    test "a search of the readers list is the same as before" do
      Radiant::Config["reader.searchable_columns"] = "forename surname email"
      assert_same_page(*both_ways {
        admin_sign_in
        get "/admin/readers", params: { q: "ann" }
      }.map { without_search(_1) })
      get "/admin/readers", params: { q: "ann" }
      assert_select "#index_search_bar input[type=search][name=q][value=ann][aria-label]"
      assert_select "#index_search_bar a[href='/admin/readers']", "Show all"
      assert_select "td.name a", "Ann Smith"
      assert_select "td.name a", text: "Bo Li", count: 0
    end

    test "the edit page is the same as before, with the photo where the Gravatar was" do
      @ann.update!(photo_upload: jpeg)
      assert_same_page(*both_ways do
        admin_sign_in
        get "/admin/readers/#{@ann.id}/edit"
      end)
      assert_select "#avatar img.photo.avatar[width='96']"
      assert_select "#avatar input[type=checkbox][name='reader[remove_photo]']"
      assert_select "#groups li#group_#{@north.id} input[checked]"
      assert_select "label[for=reader_post_line1]", "Postal address"
    end

    test "the edit page shows initials for a reader without a photo, and no remove box" do
      assert_same_page(*both_ways do
        admin_sign_in
        get "/admin/readers/#{@bo.id}/edit"
      end)
      assert_select "#avatar span.photo.initials", "BL"
      assert_select "#avatar input[type=checkbox]", count: 0
    end

    test "the new reader page is the same as before" do
      assert_same_page(*both_ways do
        admin_sign_in
        get "/admin/readers/new"
      end)
      assert_select "#avatar", count: 0
      assert_select "input[type=submit][value='Create reader']"
    end

    test "a refused new reader is the same as before" do
      assert_same_page(*both_ways do
        admin_sign_in
        post "/admin/readers", params: { reader: { forename: "Cy", surname: "", email: "nope" } }
      end)
      assert_select "#error"
    end

    test "a refused change is the same as before" do
      assert_same_page(*both_ways do
        admin_sign_in
        patch "/admin/readers/#{@ann.id}", params: { reader: { email: "" } }
      end)
      assert_select "#error"
    end

    # What they do.

    test "a reader made here is activated and welcomed, and kept in the chosen groups" do
      admin_sign_in
      assert_difference -> { Reader.count } do
        post "/admin/readers", params: { reader: { forename: "Cy", surname: "Tan", email: "cy@example.nz", password: "Rimu2024",
                                                   password_confirmation: "Rimu2024", group_ids: [@north.id] } }
      end
      assert_redirected_to "/admin/readers"
      assert_equal "Reader saved", flash[:notice]
      cy = Reader.find_by(email: "cy@example.nz")
      assert cy.activated?
      assert_equal [@north], cy.groups.to_a
      assert_equal "Rimu2024", cy.clear_password
      assert_includes ActionMailer::Base.deliveries.flat_map(&:to), "cy@example.nz"
    end

    test "changes are saved, and save and continue comes back to the form" do
      admin_sign_in
      patch "/admin/readers/#{@ann.id}", params: { reader: { nickname: "annabel", group_ids: [@growers.id], disabled: "1" } }
      assert_redirected_to "/admin/readers"
      @ann.reload
      assert_equal ["annabel", [@growers], true], [@ann.nickname, @ann.groups.to_a, @ann.disabled]
      patch "/admin/readers/#{@ann.id}", params: { reader: { phone: "09 123" }, continue: "Save and Continue Editing" }
      assert_redirected_to "/admin/readers/#{@ann.id}/edit"
    end

    test "an admin can remove a reader's photo" do
      @ann.update!(photo_upload: jpeg)
      admin_sign_in
      patch "/admin/readers/#{@ann.id}", params: { reader: { remove_photo: "1" } }
      assert_not @ann.reload.photo?
    end

    test "leaving the photo box unticked keeps the photo" do
      @ann.update!(photo_upload: jpeg)
      admin_sign_in
      patch "/admin/readers/#{@ann.id}", params: { reader: { remove_photo: "0", phone: "1" } }
      assert @ann.reload.photo?
    end

    test "a reader is removed with the list's link" do
      admin_sign_in
      assert_difference -> { Reader.count }, -1 do
        delete "/admin/readers/#{@bo.id}"
      end
      assert_redirected_to "/admin/readers"
    end

    test "a reader who is also a user can't be removed from the list" do
      admin_sign_in
      get "/admin/readers"
      assert_select "tr td.actions span.action.disabled", 1 # the admin's own reader account
    end

    test "the names_equal list shows readers whose forename and surname are the same" do
      @bo.update!(forename: "Li", surname: "Li")
      admin_sign_in
      get "/admin/readers", params: { names_equal: "1" }
      assert_select "td.name a", count: 1
    end

    test "the pages are for administrators only" do
      User.create!(name: "Des", login: "des", email: "des@example.nz", password: "password", password_confirmation: "password",
                   designer: true)
      admin_sign_in("des")
      get "/admin/readers"
      assert_redirected_to "/admin/pages"
      assert_equal "You must be an administrator to add or modify readers", flash[:error]
    end

    # The membership manager gives a reader with only one name no full name.
    test "a reader with no name can still be edited" do
      @ann.update_columns(name: nil, forename: nil, surname: nil, nickname: nil)
      admin_sign_in
      get "/admin/readers/#{@ann.id}/edit"
      assert_response :success
      assert_select "title", /\(unnamed\)/
    end

    test "signing in is needed" do
      get "/admin/readers"
      assert_redirected_to "/admin/login"
    end

    test "the admin menu has a Readers tab" do
      admin_sign_in
      get "/admin/readers"
      assert_select "#navigation a[href='/admin/readers']", "Readers"
      assert_select "#secondary_navigation a.current[href='/admin/readers']", "Readers"
    end
  end
end
