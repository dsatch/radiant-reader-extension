require "csv"

module RadiantReader
  # The reader account rules, moved from the old Reader model
  # (app/models/reader.rb) so they run without Rails. A reader is passed
  # in as anything with the old columns (name, forename, surname,
  # nickname, email, phone, mobile, post_line1 and so on); finding,
  # saving and signing in are left to the Rails layer.
  #
  # Unchanged apart from where noted. Passwords and sign-in (authlogic)
  # wait for the sign-in decision in radiant/radiant#467.
  module Accounts
    # The admin user's columns a reader shares, copied both ways.
    USER_COLUMNS = %w[name email created_at password password_confirmation notes].freeze

    # The old RFC822 address pattern (lib/rfc822.rb, by Cal Henderson and
    # Tim Fletcher, CC BY-SA 2.5), matched byte by byte, with one change
    # (Dean, 16 Dec 2026): it also accepts non-ASCII characters, which the
    # old pattern crashed on. ASCII addresses are judged as before.
    EMAIL = begin
      qtext = '[^\\x0d\\x22\\x5c]'
      dtext = '[^\\x0d\\x5b-\\x5d]'
      atom = '[^\\x00-\\x20\\x22\\x28\\x29\\x2c\\x2e\\x3a-\\x3c\\x3e\\x40\\x5b-\\x5d\\x7f]+'
      quoted_pair = '\\x5c[\\x00-\\x7f]'
      domain_literal = "\\x5b(?:#{dtext}|#{quoted_pair})*\\x5d"
      quoted_string = "\\x22(?:#{qtext}|#{quoted_pair})*\\x22"
      sub_domain = "(?:#{atom}|#{domain_literal})"
      word = "(?:#{atom}|#{quoted_string})"
      domain = "#{sub_domain}(?:\\x2e#{sub_domain})*"
      local_part = "#{word}(?:\\x2e#{word})*"
      Regexp.new("\\A#{local_part}\\x40#{domain}\\z".b, Regexp::NOENCODING)
    end

    module_function

    # Rails 2.3's rule: nil, false, empty, or only ASCII whitespace (so a
    # non-breaking space counts as content).
    def blank?(value)
      case value
      when String then !value.match?(/\S/)
      when nil, false then true
      else value.respond_to?(:empty?) && value.empty?
      end
    end
    def present?(value) = !blank?(value)

    # The full name from its parts.
    def join_name_parts(forename, surname) = [forename, surname].reject { blank?(_1) }.join(" ")

    # Before saving: a changed forename or surname rebuilds the full name;
    # otherwise a changed full name is split into forename and surname
    # (first and last words). Missing parts are filled from the full name,
    # and a missing full name from the parts. Gives [name, forename, surname].
    def combine_names(name:, forename:, surname:, changed:)
      changed = changed.map(&:to_s)
      if changed.include?("forename") || changed.include?("surname")
        name = join_name_parts(forename, surname)
      elsif changed.include?("name") && present?(name)
        forename = name.split(/\s+/).first
        surname = name.split(/\s+/).last
      end
      if present?(name)
        forename ||= name.split(/\s+/).first
        surname ||= name.split(/\s+/).last
      end
      name ||= join_name_parts(forename, surname)
      [name, forename, surname]
    end

    def preferred_name(reader) = present?(reader.nickname) ? reader.nickname : reader.name
    def preferred_informal_name(reader) = present?(reader.nickname) ? reader.nickname : reader.forename

    # A file name from the reader's name: lower case, with anything but
    # letters, digits and _ as _.
    def filename(reader) = reader.name.downcase.gsub(/\W/, "_")

    def postal_address?(reader) = present?(reader.post_line1) && present?(reader.post_city)

    def postal_address(reader, home_country: "USA")
      PostalAddress.new(line_1: reader.post_line1, line_2: reader.post_line2, city: reader.post_city,
                        region: reader.post_province, postal_code: reader.postcode, country: reader.post_country,
                        home_country:)
    end

    # The checks on saving a reader, in the old order, as [field, error,
    # options]. lookups: nickname_taken (another reader has the nickname),
    # email_user (the admin user with the email, if any) and email_reader
    # (the reader with the email, if any); own_user and own: the reader's
    # admin user and the reader itself. A password is checked on a new
    # reader or when it's being changed.
    def errors(reader, new_record:, password_changed:, nickname_taken:, email_user:, email_reader:, own_user:, own:)
      errors = []
      %i[name forename surname email].each { |f| errors << [f, :blank, {}] if blank?(reader.public_send(f)) }
      errors << [:nickname, :taken, {}] if present?(reader.nickname) && nickname_taken
      %i[name forename surname].each do |f|
        value = reader.public_send(f)
        errors << [f, :too_long, { count: 100 }] if value.nil? || value.length > 100
      end
      checking_password = new_record || password_changed
      if checking_password
        errors << [:password, :too_short, { count: 5 }] if reader.password.nil? || reader.password.length < 5
        if !reader.password_confirmation.nil? && reader.password_confirmation != reader.password
          errors << [:password, :confirmation, {}]
        end
      end
      if email_user && email_user != own_user
        errors << [:email, :taken_by_author, {}]
      elsif email_reader && email_reader != own
        errors << [:email, :taken, {}]
      end
      errors << [:email, :invalid, {}] unless valid_email?(reader.email)
      errors
    end

    # Whether an address fits the pattern. Non-ASCII characters must be
    # valid UTF-8.
    def valid_email?(email)
      email = email.to_s.dup.force_encoding(Encoding::UTF_8)
      email.valid_encoding? && email.b.match?(EMAIL)
    end

    def activated?(reader) = !inactive?(reader)
    def inactive?(reader) = reader.activated_at.nil?

    # Activating a reader: set activated_at to now (UTC), then send the
    # welcome message and each of their groups' welcomes.
    def activation_time(now = Time.now) = now.utc

    # Who appears in the reader directory, by the reader.directory_visibility
    # setting: :all, :none, or [:in_groups, ids] for the readers in any of
    # the viewer's groups.
    def directory(visibility, viewer)
      case visibility
      when "public" then :all
      when "private" then viewer ? :all : :none
      when "grouped" then viewer ? [:in_groups, viewer.group_ids] : :none
      else :none
      end
    end

    # Whether the viewer may see the reader: themselves, or anyone in the
    # directory they see. in_directory: whether the reader is in it.
    def visible_to?(reader, viewer, in_directory:) = !!(viewer && viewer == reader) || in_directory

    # Whether the reader may see something with groups: it has none, or
    # they share one.
    def can_see?(reader_groups, its_groups) = its_groups.empty? || (its_groups & reader_groups).any?

    # The reader search: each column in the reader.searchable_columns
    # setting (space-separated) containing the query, as SQL with binds.
    # As before, % and _ in a query act as wildcards.
    def search_conditions(searchable_columns, query)
      columns = searchable_columns.to_s.split(" ")
      [columns.map { "#{_1} LIKE ?" }.join(" OR "), *columns.map { "%#{query}%" }]
    end

    # A reader made for an admin user: the shared columns copied (so the
    # reader takes the user's created_at), the user's password hash and
    # salt kept, and activated as of that created_at.
    def attributes_from_user(user)
      USER_COLUMNS.to_h { [_1, user.public_send(_1)] }
                  .merge("crypted_password" => user.password, "password_salt" => user.salt,
                         "activated_at" => user.created_at)
    end

    # What to copy to the reader's admin user when the reader is saved:
    # the shared columns that changed, and the password if its hash
    # changed. Nothing when the save came from the user.
    def user_updates(changed:, attributes:, crypted_password_changed:, password:, from_user: false)
      return {} if from_user

      updates = attributes.slice(*(USER_COLUMNS & changed.map(&:to_s)))
      updates["password"] = password if crypted_password_changed
      updates
    end

    # The directory's CSV: a heading row (header gives each column's
    # heading, the old activerecord.attributes.reader.* translations), then
    # each reader's forename, surname, email, phone, mobile and postal
    # address.
    CSV_COLUMNS = %w[forename surname email phone mobile postal_address].freeze

    def csv(readers, header: ->(column) { column }, home_country: "USA")
      CSV.generate do |csv|
        csv << CSV_COLUMNS.map { header.(_1) }
        readers.each do |r|
          csv << CSV_COLUMNS.map { _1 == "postal_address" ? postal_address(r, home_country:).to_s : r.public_send(_1) }
        end
      end
    end

    # The fields the account pages take, as Dean decided (19 Dec 2026): the
    # old pages saved any reader column posted, so a reader could set their
    # own disabled flag, activation date or admin user link. Registration
    # and the account settings take names, email and password; the profile
    # form takes the fields the settings switch on. group_ids is checked
    # apart. Another gem adds its own form fields with add_form_fields.
    ACCOUNT_FIELDS = %w[forename surname nickname email password password_confirmation].freeze
    PROFILE_FIELDS = %w[forename surname nickname phone mobile post_country post_line1 post_line2 post_city
                        post_province postcode unshareable photo_upload remove_photo].freeze

    def form_fields(config = {})
      optional = {
        "honorific" => config["reader.show_honorifics?"],
        "dob" => config["reader.show_dobs?"], "dob_secret" => config["reader.show_dobs?"],
        "post_organisation" => config["reader.postal.use_organisation?"],
        "description" => config["reader.show_descriptions?"]
      }
      (ACCOUNT_FIELDS + PROFILE_FIELDS + optional.select { |_, on| on }.keys + extra_form_fields).uniq
    end

    def extra_form_fields = (@extra_form_fields ||= [])
    def add_form_fields(*fields) = extra_form_fields.concat(fields.flatten.map(&:to_s)).uniq!

    # Changing the email address or setting a new password needs the
    # current password, as Dean decided (19 Dec 2026). The old settings page
    # had a check for it that was never used.
    def needs_current_password?(reader, fields)
      new_password = !blank?(fields["password"])
      new_email = fields.key?("email") && fields["email"].to_s.strip.downcase != reader.email.to_s.strip.downcase
      new_password || new_email
    end

    # The public groups a form's subscription boxes set, keeping the
    # reader's other groups, as Dean decided for the membership manager's
    # forms: saving changes only the groups whose boxes the form shows. The
    # old form replaced all the reader's groups with the ones ticked. Nil if
    # the form showed no boxes.
    def subscribed_group_ids(current_ids, public_ids, ticked_ids)
      return nil if ticked_ids.nil?

      ticked = ticked_ids.map(&:to_s).reject(&:empty?).map(&:to_i)
      (current_ids - public_ids) | (ticked & public_ids)
    end
  end
end
