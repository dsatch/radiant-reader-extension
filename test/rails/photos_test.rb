require "rails/test_helper"
require_relative "../support/reader_pages"
require "tmpdir"

module RadiantReader
  # Readers' own photos, in place of Gravatars, as Dean decided on 19
  # December 2026: optional, JPEG, PNG or WebP up to 5 MB, turned the right
  # way up and saved without their metadata, shown as square thumbnails at
  # 18, 40 and 128 pixels, initials without one, and removable.
  class PhotosTest < ActionDispatch::IntegrationTest
    include ReaderPages

    setup do
      @dir = Dir.mktmpdir("photos")
      # Listed in the directory, which shows only readers marked not disabled.
      @ann.update!(disabled: false)
      @bo.update!(activated_at: 1.month.ago, disabled: false)
    end
    teardown { FileUtils.remove_entry(@dir) }

    # A test photo, 600 by 400 as stored: with EXIF saying where it was
    # taken and to turn it a quarter, as phones do.
    def photo(name = "holiday.jpg", width: 600, height: 400, exif: true, **options)
      bands = [120, 60, 200].map { Vips::Image.black(width, height).add(_1).cast(:uchar) }
      image = bands[0].bandjoin(bands[1..]).copy
      if exif
        image.set_type(GObject::GSTR_TYPE, "exif-ifd0-Make", "SecretCam (SecretCam, ASCII, 10 components, 10 bytes)")
        image.set_type(GObject::GSTR_TYPE, "exif-ifd3-GPSLatitude",
                       "37/1 47/1 0/1 (37, 47, 0, Rational, 3 components, 24 bytes)")
        image.set_type(GObject::GINT_TYPE, "orientation", 6)
      end
      path = File.join(@dir, name)
      image.write_to_file(path, **options)
      path
    end

    def upload(path, type = "image/jpeg") = Rack::Test::UploadedFile.new(path, type)

    def put_photo(file, **fields)
      put "/directory/readers/#{@ann.id}", params: { reader: { photo_upload: file }.merge(fields) }
    end

    def metadata(blob) = Vips::Image.new_from_buffer(blob.download, "").get_fields.grep(/exif|xmp|iptc|orientation|gps/i)

    test "the profile form has an optional photo field, after the names" do
      sign_in
      get "/account/edit_profile"
      assert_select "form.friendly[enctype='multipart/form-data']"
      assert_select "p.photo_upload input[type=file][name='reader[photo_upload]'][accept='image/jpeg,image/png,image/webp']"
      assert_select "p.photo_upload label", "Photo"
      assert_select "p.photo_upload input[name='reader[remove_photo]']", 0, "nothing to remove yet"
      fields = css_select("form.friendly input, form.friendly select").map { _1["name"] }
      assert_operator fields.index("reader[photo_upload]"), :>, fields.index("reader[nickname]")
      assert_operator fields.index("reader[photo_upload]"), :<, fields.index("reader[phone]")
    end

    test "an upload is turned the right way up, cut to 1024 pixels and saved without its metadata" do
      sign_in
      path = photo(width: 3000, height: 2000)
      assert_not_empty Vips::Image.new_from_file(path).get_fields.grep(/exif/), "the test photo has EXIF"
      put_photo upload(path)
      assert_redirected_to "http://www.example.com/account"
      stored = @ann.reload.photo
      assert stored.attached?
      assert_equal ["photo.jpg", "image/jpeg"], [stored.filename.to_s, stored.content_type]
      image = Vips::Image.new_from_buffer(stored.download, "")
      assert_equal [683, 1024], [image.width, image.height], "turned a quarter, longer side 1024"
      assert_empty metadata(stored)
    end

    test "PNG and WebP are kept as they are, and a small photo isn't enlarged" do
      sign_in
      put_photo upload(photo("me.png", width: 300, height: 200, exif: false), "image/png")
      assert_equal ["photo.png", "image/png", 300], [@ann.reload.photo.filename.to_s, @ann.photo.content_type,
                                                     Vips::Image.new_from_buffer(@ann.photo.download, "").width]
      put_photo upload(photo("me.webp", width: 300, height: 200, exif: false), "image/webp")
      assert_equal ["photo.webp", "image/webp"], [@ann.reload.photo.filename.to_s, @ann.photo.content_type]
    end

    test "the type is read from the file, not its name or what the browser says" do
      sign_in
      gif = photo("cat.gif", exif: false)
      fake = File.join(@dir, "notes.jpg")
      File.write(fake, "Not a photo at all")
      [upload(gif, "image/jpeg"), upload(fake, "image/jpeg")].each do |file|
        put_photo file
        assert_response :success
        assert_select "span.error-with-field > input#reader_photo_upload"
        assert_select "span.formnote.error", /this isn't a JPEG, PNG or WebP photo/
        refute @ann.reload.photo.attached?
      end
    end

    test "a failed upload shows the profile form with the reason, and saves nothing else" do
      sign_in
      path = File.join(@dir, "big.jpg")
      File.binwrite(path, "\xFF\xD8\xFF".b + ("x" * (5 * 1024 * 1024)))
      put_photo upload(path), phone: "07 999"
      assert_response :success
      assert_select "h1", "Edit your profile"
      assert_select "span.formnote.error", /this is over 5 MB/
      assert_nil @ann.reload.phone
    end

    test "a broken JPEG and one that opens into too many pixels are refused" do
      sign_in
      broken = File.join(@dir, "broken.jpg")
      File.binwrite(broken, File.binread(photo).byteslice(0, 300))
      put_photo upload(broken)
      assert_select "span.formnote.error", /this photo couldn't be read/

      huge = photo("huge.png", width: 8000, height: 5001, exif: false, compression: 9)
      assert_operator File.size(huge), :<, PhotoUpload::MAX_BYTES
      put_photo upload(huge, "image/png")
      assert_select "span.formnote.error", /under 40 megapixels/
      refute @ann.reload.photo.attached?
    end

    test "a photo is shown as square thumbnails at 18, 40 and 128 pixels, sharp on high-density screens" do
      sign_in
      put_photo upload(photo)
      Radiant::Config["reader.directory_visibility"] = "public"
      { "/directory" => [18, "tr.reader td.photo a img.photo"], "/directory/profile" => [40, "#person .speaker a img.photo.offset"],
        "/account/edit_profile" => [128, "p.photo_upload img.photo"] }.each do |page, (size, selector)|
        get page
        img = css_select(selector).first
        assert img, "#{page}: #{selector}"
        assert_equal [size.to_s, size.to_s, "annie", "annie"], [img["width"], img["height"], img["alt"], img["title"]]
        get img["src"]
        assert_response :redirect
        follow_redirect!
        thumb = Vips::Image.new_from_buffer(response.body, "")
        assert_equal [size * 2, size * 2], [thumb.width, thumb.height], page
        assert_empty thumb.get_fields.grep(/exif|xmp|iptc|orientation|gps/i)
      end
    end

    test "readers without a photo still show their initials" do
      sign_in
      Radiant::Config["reader.directory_visibility"] = "public"
      put_photo upload(photo)
      get "/directory"
      assert_select "tr.reader td.photo img.photo", 1
      assert_select "tr.reader td.photo span.photo.initials", "BL"
    end

    test "a reader can replace or remove their photo" do
      sign_in
      put_photo upload(photo)
      first = @ann.reload.photo.blob
      put_photo upload(photo("new.png", exif: false), "image/png")
      refute_equal first, @ann.reload.photo.blob
      get "/account/edit_profile"
      assert_select "p.photo_upload input[type=checkbox][name='reader[remove_photo]']"
      assert_select "p.photo_upload label[for=reader_remove_photo]", "Remove your photo"
      put "/directory/readers/#{@ann.id}", params: { reader: { remove_photo: "1" } }
      refute @ann.reload.photo.attached?
      get "/directory/profile"
      assert_select "#person span.photo.initials", "AS"
    end

    test "a new upload wins over the remove box, and an empty field changes nothing" do
      sign_in
      put_photo upload(photo)
      put "/directory/readers/#{@ann.id}", params: { reader: { photo_upload: "", phone: "07 1" } }
      assert @ann.reload.photo.attached?
      put_photo upload(photo("new.png", exif: false), "image/png"), remove_photo: "1"
      assert_equal "image/png", @ann.reload.photo.content_type
    end

    test "admins can remove any reader's photo" do
      sign_in
      put_photo upload(photo)
      @ann.reload.remove_photo!
      refute @ann.reload.photo.attached?
      assert_equal 0, ActiveStorage::Attachment.count
    end

    test "a photo can only be given through the photo field" do
      sign_in
      blob = ActiveStorage::Blob.create_and_upload!(io: File.open(photo), filename: "x.jpg", content_type: "image/jpeg")
      put "/directory/readers/#{@ann.id}", params: { reader: { photo: blob.signed_id } }
      refute @ann.reload.photo.attached?
    end

    test "the profile form with a photo, and with a refused one, matches the old views with the photo field" do
      sign_in
      put_photo upload(photo)
      { "with a photo" => -> { sign_in; get "/account/edit_profile" },
        "with a refused photo" => lambda {
          sign_in
          fake = File.join(@dir, "fake.jpg")
          File.write(fake, "Not a photo")
          put_photo upload(fake)
        } }.each do |name, requests|
        new, old = both_ways(&requests)
        assert_same_page old, new
        assert_match(name == "with a photo" ? /img/ : /this isn&#39;t a JPEG|this isn't a JPEG/, new.last, name)
      end
    end

    test "only the profile form shows photo errors; other failed profile saves show the account form, as before" do
      sign_in
      put "/directory/readers/#{@ann.id}", params: { reader: { email: "", current_password: "Pinewood7" } }
      assert_select "h1", "Preferences"
    end
  end
end
