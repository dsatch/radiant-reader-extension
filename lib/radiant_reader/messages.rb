module RadiantReader
  # The reader message rules, moved from the old Message, MessageFunction
  # and MessageReader models, the notifier and the admin message page's
  # send action (app/models/message.rb, message_function.rb,
  # message_reader.rb, reader_notifier.rb,
  # app/controllers/admin/messages_controller.rb), so they run without
  # Rails. Records are passed in as anything with the old columns.
  #
  # Unchanged apart from five fixes Dean decided on 16 December 2026,
  # each marked "Fix". The "newsletter readers in selected groups" option
  # isn't here: NZFFA added it to its fork, and the membership manager
  # ports it with its newsletter group setting.
  module Messages
    # The message functions: messages sent for a purpose, such as the
    # welcome. Each one's description is the message_functions.<name>
    # translation.
    FUNCTIONS = %w[welcome invitation group_welcome group_invitation password_reset activation].freeze

    # Radiant's statuses, by id. Messages start as Draft.
    STATUSES = { 1 => "Draft", 50 => "Reviewed", 90 => "Scheduled", 100 => "Published", 101 => "Hidden" }.freeze
    PUBLISHED = 100

    # The admin message page's delivery options, in its order.
    DELIVERY_OPTIONS = %w[all unsent inactive selected_groups].freeze

    module_function

    def blank?(value) = Accounts.blank?(value)

    # A function by name, ignoring case; nil for a blank or unknown name.
    def function(name, functions = FUNCTIONS)
      return nil if blank?(name)

      functions.find { _1.downcase == name.to_s.downcase }
    end

    # The functions with another added, unless it's there already.
    def add_function(functions, name) = function(name, functions) ? functions : functions + [name]

    def humanize_function(name) = name.to_s.gsub("_", " ")
    def function_description_key(name) = "message_functions.#{name}"

    # A message with a known function is administrative. (The old lists
    # went by whether function_id was filled in at all; see
    # administrative_listed?. Function ids are compared exactly here; the
    # old SQL compared them in MySQL, which can ignore case and trailing
    # spaces, but the admin form only stores the standard names.)
    def administrative?(function_id, functions = FUNCTIONS) = !function(function_id, functions).nil?
    def administrative_listed?(function_id) = !function_id.nil? && function_id != ""
    def ordinary_listed?(function_id) = !administrative_listed?(function_id)

    def status_name(status_id) = STATUSES[Integer(status_id.to_s, exception: false)]
    def published?(status_id) = status_id.to_s == PUBLISHED.to_s

    # The published lists (such as a group's messages) include Hidden.
    def published_listed?(status_id) = !status_id.nil? && status_id.to_i >= PUBLISHED

    # The checks on saving a message.
    def errors(message)
      %i[subject body].filter_map { |f| [f, :blank, {}] if blank?(message.public_send(f)) }
    end

    # The message to send for a function, from messages (each with
    # function_id, group_ids, updated_at and created_at): the most
    # recently updated one for that function belonging to the group, or,
    # with no group, the most recent with no groups.
    #
    # Fix: when the group has no message of its own, the one with no
    # groups is used, as the old code's comment said; it used to fail.
    # (A group's welcome is different: it goes only when the group has its
    # own, as before; see Groups.welcome.)
    def functional(messages, function_name, group_id = nil)
      matching = newest_first(messages.select { _1.function_id == function_name.to_s })
      ungrouped = matching.find { _1.group_ids.empty? }
      return ungrouped if group_id.nil?

      matching.find { _1.group_ids.include?(group_id) } || ungrouped
    end

    # Newest first by updated_at, then created_at; missing times last, as
    # MySQL sorts them descending.
    def newest_first(messages)
      messages.each_with_index.sort_by { |m, i| [m.updated_at ? 0 : 1, m.updated_at ? -m.updated_at.to_f : 0, m.created_at ? 0 : 1, m.created_at ? -m.created_at.to_f : 0, i] }.map(&:first)
    end

    # The readers a message can go to: everyone in its groups, or every
    # reader when it has none. readers: each with id, activated_at and
    # group_ids.
    def possible_readers(readers, message_group_ids)
      return readers if message_group_ids.empty?

      readers.select { _1.group_ids.intersect?(message_group_ids) }
    end

    # The readers a message has been sent to: deliveries (each with
    # reader_id and sent_at) sent by now.
    #
    # Fix: the old list stopped at the time the server last started, so
    # sends since then didn't count as delivered.
    def delivered_reader_ids(deliveries, now: Time.now)
      deliveries.select { _1.sent_at && _1.sent_at <= now }.map(&:reader_id)
    end

    def delivered_to?(delivered_reader_ids, reader_id) = delivered_reader_ids.include?(reader_id)

    # The delivery record to show a reader, if they've been sent it.
    def delivery_to(deliveries, reader_id, now: Time.now)
      return nil unless delivered_to?(delivered_reader_ids(deliveries, now:), reader_id)

      deliveries.find { _1.reader_id == reader_id && _1.sent_at && _1.sent_at <= now }
    end

    # Who a delivery option sends to, or nil for an unknown option (the
    # page just reloads). Selected groups go to everyone in them, whatever
    # the message's own groups; choosing none sends to no one.
    def recipients(option, readers:, message_group_ids:, delivered_reader_ids:, selected_group_ids: [])
      possible = possible_readers(readers, message_group_ids)
      case option
      when "all" then possible
      when "inactive" then possible.select { _1.activated_at.nil? }
      when "unsent"
        delivered_reader_ids.any? ? possible.reject { delivered_reader_ids.include?(_1.id) } : possible
      when "selected_groups"
        selected_group_ids.empty? ? [] : readers.select { _1.group_ids.intersect?(selected_group_ids) }
      end
    end

    # Sends to each reader with the block; a reader whose send raises an
    # error is a failure. Gives the failures.
    def deliver(readers)
      readers.reject do |reader|
        yield reader
        true
      rescue StandardError
        false
      end
    end

    # What the send action does next, from the counts: its notice
    # (:all_failed, :some_failed or :delivered) and, unless all failed,
    # the message's new status and the groups to record it went to.
    #
    # Sending to no one counts as all failed, as before.
    #
    # Fix (publish on send): a sent message is marked Published, which the
    # old code meant to do, so group message lists show it.
    # Fix (record every send): sends to all, inactive or unsent are
    # recorded too, with no groups; the old page failed after sending them.
    def outcome(failures:, readers:, selected_group_ids: nil)
      return { notice: :all_failed } if failures == readers

      { notice: failures.positive? ? :some_failed : :delivered, status_id: PUBLISHED, target_group_ids: selected_group_ids || [] }
    end

    # The message email's headers. config: the Radiant settings (email.*,
    # site.host). sender: the name and address of the admin who wrote it,
    # used when the settings are blank.
    #
    # Fix: the subject starts with email.prefix and Reply-To is the sender
    # address, which the old notifier meant to set but didn't.
    def email(to:, subject:, config:, sender_name:, sender_address:)
      name = config["email.name"] || sender_name
      address = config["email.address"] || sender_address
      { to:, from: "#{name} <#{address}>", reply_to: address, subject: "#{config['email.prefix']}#{subject}",
        layout: config["email.layout"] || "email", host: config["site.host"] || "www.example.com", content_type: "text/html" }
    end
  end
end
