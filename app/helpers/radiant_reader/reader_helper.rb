module RadiantReader
  # From the old app/helpers/reader_helper.rb: the parts the sign-in,
  # activation and password pages use. The rest comes with the pages that
  # use it. Its Gravatar helpers aren't ported: readers will upload their
  # own photos instead (Dean, 19 Dec 2026).
  module ReaderHelper
    # The record's errors as a list, leaving out some fields, with each
    # field's last error as before. Messages come from the locale file and
    # may hold a link, so they're shown as written.
    def error_messages_except(record, excluded_fields)
      errors = errors_except(record, excluded_fields)
      return if errors.empty?

      nodes = errors.map do |key, value|
        content_tag(:li, content_tag(:strong, key.to_s.humanize.titleize) + ": #{value}".html_safe)
      end
      content_tag(:ul, safe_join(nodes, "\n"), class: "error_list")
    end

    private

    def errors_except(record, excluded_fields)
      record.errors.each_with_object({}) do |error, results|
        results[error.attribute] = error.message unless excluded_fields.include?(error.attribute.to_sym)
      end
    end
  end
end
