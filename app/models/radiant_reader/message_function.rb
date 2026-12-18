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
    def self.names = @names ||= Messages::FUNCTIONS.dup

    def symbol = name.downcase.to_sym
    def to_s = name
    def description = I18n.t(Messages.function_description_key(name))
    def humanize = Messages.humanize_function(name)
    def ==(other) = other.is_a?(MessageFunction) && other.name == name
  end
end
