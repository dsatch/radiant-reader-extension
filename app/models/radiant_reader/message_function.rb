module RadiantReader
  # A purpose a message is sent for, such as the welcome, from the old
  # app/models/message_function.rb. The names are in Messages::FUNCTIONS;
  # another extension can add one with MessageFunction.add.
  class MessageFunction
    attr_reader :name

    def initialize(name) = @name = name

    def self.[](value)
      name = Messages.function(value, names)
      name && new(name)
    end

    def self.add(name) = @names = Messages.add_function(names, name.to_s)
    def self.find_all = names.map { new(_1) }

    # What the message form offers: every function but the invitation,
    # which nothing sends, unless the message has it already (Dean,
    # 2 Jan 2027).
    def self.offered_to(message) = find_all.select { !_1.never_sent? || _1 == message.function }

    # What the settings page lists: the functions sent for the whole site,
    # and any other that has a message with no groups, so it can be found
    # and put right.
    def self.for_site = find_all.select { !(_1.never_sent? || _1.needs_group?) || Message.functional(_1.name) }

    def self.names = @names ||= Messages::FUNCTIONS.dup

    def never_sent? = name == "invitation"
    def needs_group? = name == "group_welcome"
    def for_every_group? = name == "group_invitation"

    def symbol = name.downcase.to_sym
    def to_s = name
    def description = I18n.t(Messages.function_description_key(name))
    def humanize = Messages.humanize_function(name)
    def ==(other) = other.is_a?(MessageFunction) && other.name == name
  end
end
