module RadiantReader
  # A group's hold on a page (or any other record), from the old
  # app/models/permission.rb. permitted_type keeps the record's class name
  # as stored, such as "Page".
  class Permission < ActiveRecord::Base
    # Optional, as in Rails 2.3.
    belongs_to :group, optional: true
    belongs_to :permitted, polymorphic: true, optional: true

    # The reader's own models are stored under their old class names, so
    # existing permissions find them.
    STORED_TYPES = { "Message" => "RadiantReader::Message" }.freeze

    def self.polymorphic_class_for(name) = super(STORED_TYPES.fetch(name, name))

    # The type the old lookups compared: the record's own class name (not
    # its base class, so a page subclass isn't found, as before), or its
    # stored name for the reader's own models.
    def self.stored_type(object) = object.class.respond_to?(:polymorphic_name) && STORED_TYPES.key?(object.class.polymorphic_name) ? object.class.polymorphic_name : object.class.name

    scope :for, ->(object) { where(permitted_id: object.id, permitted_type: Permission.stored_type(object)) }
    scope :to_groups, ->(ids) { where(group_id: ids) }
  end
end
