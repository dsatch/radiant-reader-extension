module RadiantReader
  # The tags a message can use, with their help, for its Available Tags
  # list (Dean, 26 December 2026): every page tag, other extensions'
  # included, as Radiant lists them for pages, with those that work only
  # in emails first.
  module MessageTagReference
    # How the help of a tag that works only in emails starts.
    EMAIL_ONLY = /\A\s*Only for use in emails/

    module_function

    # descriptions: a page class's tag_descriptions, { name => help }.
    # Gives [the email tags, the others], each [[name, help], ...] by name.
    def split(descriptions) = descriptions.sort.partition { |_name, help| help.match?(EMAIL_ONLY) }
  end
end
