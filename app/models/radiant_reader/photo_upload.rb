module RadiantReader
  # Readers' own photos, in place of Gravatars (Dean, 19 Dec 2026). A photo
  # is optional: JPEG, PNG or WebP, up to 5 MB. An upload is turned the
  # right way up, cut down to 1024 pixels on its longer side and saved
  # without its metadata (EXIF and the like, which can say where and when
  # it was taken), so the file as uploaded isn't kept. Square thumbnails at
  # 18, 40 and 128 pixels are made from it the first time each is shown,
  # at twice those sizes so they're sharp on high-density screens. Readers
  # without a photo show their initials. Resizing needs libvips.
  module PhotoUpload
    extend ActiveSupport::Concern

    TYPES = { "image/jpeg" => "jpg", "image/png" => "png", "image/webp" => "webp" }.freeze
    MAX_BYTES = 5 * 1024 * 1024
    # Refused before resizing, to keep a small file that opens into a huge
    # image from tying up the server: 40 million pixels is a 7,700 by 5,200
    # photo, more than most phones take.
    MAX_PIXELS = 40_000_000
    LONGEST_SIDE = 1024
    SIZES = { small: 18, medium: 40, large: 128 }.freeze

    # The thumbnail to show at a size: the smallest at least that big.
    def self.variant_for(size) = SIZES.find { |_, px| px >= size.to_i }&.first || :large

    included do
      has_one_attached :photo do |attachable|
        SIZES.each do |name, px|
          attachable.variant name, resize_to_fill: [px * 2, px * 2], saver: { strip: true }
        end
      end

      attr_reader :photo_upload, :remove_photo

      validate :check_photo_upload
      before_save :attach_photo_upload
      after_save :purge_removed_photo
    end

    # The file from the profile form's photo field; a blank field is no change.
    def photo_upload=(file)
      @photo_upload = file.presence
    end

    # The profile form's box to remove the photo. A new upload wins.
    def remove_photo=(value)
      @remove_photo = ActiveModel::Type::Boolean.new.cast(value)
    end

    def photo? = photo.attached? && photo.persisted?

    # For admins, who can remove any reader's photo.
    def remove_photo!
      photo.purge if photo.attached?
    end

    private

    def check_photo_upload
      return unless photo_upload

      path = photo_upload.respond_to?(:tempfile) ? photo_upload.tempfile.path : photo_upload.path
      return errors.add(:photo_upload, :photo_too_big) if File.size(path) > MAX_BYTES

      type = Marcel::MimeType.for(Pathname.new(path))
      return errors.add(:photo_upload, :photo_wrong_type) unless TYPES.key?(type)

      image = Vips::Image.new_from_file(path)
      return errors.add(:photo_upload, :photo_too_many_pixels) if image.width * image.height > MAX_PIXELS

      @photo_type = type
      @processed_photo = ImageProcessing::Vips.source(path)
                                              .resize_to_limit(LONGEST_SIDE, LONGEST_SIDE)
                                              .convert(TYPES[type])
                                              .saver(strip: true)
                                              .call
    rescue Vips::Error
      errors.add(:photo_upload, :photo_unreadable)
    end

    def attach_photo_upload
      return unless @processed_photo

      self.photo = { io: File.open(@processed_photo.path), filename: "photo.#{TYPES[@photo_type]}",
                     content_type: @photo_type }
      @remove_photo = false
    end

    def purge_removed_photo
      remove_photo! if remove_photo
      @processed_photo = nil
      @photo_upload = nil
      @remove_photo = nil
    end
  end
end
