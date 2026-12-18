module RadiantReader
  # The reader signed in for this request, as Reader.current. The old
  # reader kept it in a class variable, shared by every request the server
  # handled; Rails resets this at the end of each request.
  class Current < ActiveSupport::CurrentAttributes
    attribute :reader
  end
end
