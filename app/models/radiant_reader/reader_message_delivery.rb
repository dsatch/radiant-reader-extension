module RadiantReader
  # A record of one send of a message, and the groups it went to, from the
  # old app/models/reader_message_delivery.rb. target_group_ids is kept as
  # YAML, as the old site stored it.
  class ReaderMessageDelivery < ActiveRecord::Base
    belongs_to :message, optional: true
    serialize :target_group_ids, type: Array, coder: YAML
  end
end
