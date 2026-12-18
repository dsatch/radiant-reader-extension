module RadiantReader
  # A reader's place in a group, from the old app/models/membership.rb.
  class Membership < ActiveRecord::Base
    # Optional, as in Rails 2.3: deleting a reader left their memberships.
    belongs_to :group, optional: true
    belongs_to :reader, optional: true

    scope :for, ->(reader) { where(reader_id: reader.id) }
    scope :of, ->(group) { where(group_id: group.id) }
    # Each reader once, by name. The old scope grouped by reader; this
    # keeps each reader's first membership in a group, which works on any
    # database.
    scope :by_reader_name, lambda {
      joins(:reader)
        .where("memberships.id = (SELECT MIN(m.id) FROM memberships m " \
               "WHERE m.reader_id = memberships.reader_id AND m.group_id = memberships.group_id)")
        .reorder("readers.name ASC")
    }
  end
end
