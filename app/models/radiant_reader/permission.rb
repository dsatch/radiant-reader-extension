module RadiantReader
  # A group's hold on a page (or any other record), from the old
  # app/models/permission.rb. permitted_type keeps the record's class name
  # as stored, such as "Page".
  class Permission < ActiveRecord::Base
    # Optional, as in Rails 2.3.
    belongs_to :group, optional: true
    belongs_to :permitted, polymorphic: true, optional: true

    scope :for, ->(object) { where(permitted_id: object.id, permitted_type: object.class.name) }
    scope :to_groups, ->(ids) { where(group_id: ids) }
  end
end
