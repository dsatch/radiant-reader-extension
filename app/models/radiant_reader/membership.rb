module RadiantReader
  # A reader's place in a group, from the old app/models/membership.rb.
  # belongs_to :reader and the by_reader_name order wait for Reader.
  class Membership < ActiveRecord::Base
    belongs_to :group

    scope :for, ->(reader) { where(reader_id: reader.id) }
    scope :of, ->(group) { where(group_id: group.id) }
  end
end
