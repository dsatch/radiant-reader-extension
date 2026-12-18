module RadiantReader
  # A message's delivery to a reader, from the old
  # app/models/message_reader.rb. sent_at is when it went.
  class MessageReader < ActiveRecord::Base
    # Optional, as in Rails 2.3.
    belongs_to :message, optional: true
    belongs_to :reader, optional: true

    scope :undelivered, -> { where(sent_at: nil).or(where("message_readers.sent_at > ?", Time.current)) }
    scope :delivered, -> { where(sent_at: ..Time.current) }
    scope :to_reader, ->(reader) { where(reader_id: reader.id) }
  end
end
