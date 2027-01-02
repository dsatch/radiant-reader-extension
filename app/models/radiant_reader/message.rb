module RadiantReader
  # A message to readers, from the old app/models/message.rb. The rules are
  # in RadiantReader::Messages.
  #
  # Sending is ReaderNotifier's: see deliver_to. The old Message.except scope
  # isn't ported: it filtered on groups.id, which a message query doesn't
  # have, and nothing used it.
  class Message < ActiveRecord::Base
    include ::UserActionStamps
    include Grouped

    # Stored in permissions and anywhere else Rails records the class, as
    # the old site stored it.
    def self.polymorphic_name = "Message"

    belongs_to :layout, class_name: "::Layout", optional: true
    belongs_to :created_by, class_name: "::User", optional: true
    belongs_to :updated_by, class_name: "::User", optional: true

    has_many :message_readers
    has_many :reader_message_deliveries

    # Fix (Dean, 16 Dec 2026): the deliveries sent by now, not by when the
    # server started. Methods, not associations, since Rails keeps an
    # association's query, and with it its "now", for as long as the
    # message object lives.
    def deliveries = message_readers.delivered
    def recipients = Reader.where(id: deliveries.select(:reader_id))

    object_id_attr :filter, ::TextFilter

    default_scope { order(updated_at: :desc, created_at: :desc) }
    scope :for_function, ->(f) { where(function_id: f.to_s) }
    scope :administrative, -> { where.not(function_id: [nil, ""]) }
    scope :ordinary, -> { where(function_id: [nil, ""]) }
    scope :published, -> { where(status_id: Messages::PUBLISHED..) }

    validate do
      Messages.errors(self).each { |field, error, options| errors.add(field, error, **options) }
      errors.add(:function_id, :needs_group) if from_form && waiting_for_group?
    end

    # Set by the admin's form, which asks for a group where the function
    # needs one. Elsewhere a message can be saved before its groups.
    attr_accessor :from_form

    def filtered_body = filter.filter(body)

    # Readers.

    def possible_readers = permitted_readers

    def undelivered_readers
      recipients.exists? ? possible_readers.where.not(id: recipients.select(:id)) : possible_readers
    end

    def inactive_readers = possible_readers.inactive
    def active_readers = possible_readers.active

    # Functions.

    def function = MessageFunction[function_id]

    # The message to send for a function: the group's own, or the one
    # with no groups. Fix (Dean, 16 Dec 2026): a group without its own
    # message gets the one with no groups, where the old code failed.
    def self.functional(function, group = nil)
      messages = for_function(function)
      if group
        messages.belonging_to(group).first || messages.ungrouped.first
      else
        messages.ungrouped.first
      end
    end

    # The group it's being sent for, which r:group is in the email. A
    # message with no groups, such as an invitation for every group, can't
    # tell by itself (Dean, 2 Jan 2027). Not saved.
    attr_writer :sent_for
    def sent_for = @sent_for || group

    # One for every group that has none of its own, where its function
    # allows that.
    def for_every_group? = !!function&.for_every_group? && group_ids.empty?

    # A group's welcome is sent only when it belongs to the group, so one
    # with no groups is never sent.
    def waiting_for_group? = !!function&.needs_group? && group_ids.empty?

    def has_function? = !function.nil?
    def administrative? = has_function?

    # Status, as Radiant's pages have it.

    def status = ::Status.find(status_id)
    def status=(value)
      self.status_id = value.id
    end

    def published? = Messages.published?(status_id)

    # Fix (Dean, 16 Dec 2026): marks the message published. The old method
    # set a local variable and changed nothing, so sent messages never
    # showed in the group message lists.
    def published!
      self.status_id = Messages::PUBLISHED
      save!(validate: false)
    end

    # Deliveries.

    # These ask the database each time, so a message object kept while it's
    # being sent doesn't answer from what it loaded before.
    def delivered? = deliveries.exists?

    def record_delivery(reader)
      MessageReader.find_or_create_by!(message_id: id, reader_id: reader.id).update!(sent_at: Time.current)
    end

    # Sending.

    # Sends the message to each reader and gives those it failed for.
    # Fix (Dean, 16 Dec 2026): the message is marked published unless every
    # send failed; the old method meant to, but changed nothing.
    def deliver(readers)
      failures = []
      list = readers.respond_to?(:find_each) ? readers.find_each : readers
      count = 0
      list.each do |reader|
        count += 1
        failures << reader unless deliver_to(reader)
      end
      published! unless Messages.outcome(failures: failures.size, readers: count)[:notice] == :all_failed
      failures
    end

    # Sends the message to one reader and records it. A failure is logged
    # and gives false, as before. sender is unused, as it was.
    def deliver_to(reader, sender = nil)
      ReaderNotifier.reader_message(reader, self, sender).deliver_now
      record_delivery(reader)
      true
    rescue StandardError => e
      Rails.logger.warn "@@  delivery failed: #{e.inspect}"
      false
    end

    # The email as it would go to a reader (the first who could receive it,
    # or a reader for the admin signed in, made if need be, as before),
    # without sending it. It's built straight away, as the old one was, so
    # a tag that can't be rendered raises here.
    def preview(reader = nil)
      reader ||= possible_readers.first || Reader.for_user(::UserActionObserver.current_user)
      ReaderNotifier.reader_message(reader, self).message
    end

    def delivered_to?(reader) = deliveries.exists?(reader_id: reader.id)
    def delivery_to(reader) = (deliveries.to_reader(reader).first if delivered_to?(reader))
  end
end
