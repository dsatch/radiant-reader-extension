module RadiantReader
  # What the reader's Radius tags (RadiantReader::Tags) need from Rails, for
  # one page being rendered. See Tags for the list.
  #
  # The tags that work in email are answered here. Those that only work on
  # site pages (reader lists and their pagination, the reader signed in)
  # come with the reader's pages, and until then say so.
  class TagEnvironment
    class NotYetAvailable < Tags::TagError; end

    def initialize(page)
      @page = page
    end

    # Nobody can sign in until the account pages are ported.
    def current_reader = nil

    def find_reader(id) = Reader.find_by(id:)

    def find_group(id: nil, name: nil)
      id ? Group.find_by(id:) : Group.find_by(name:)
    end

    # The page's groups, then each parent page's (GroupedPage).
    def page_group_chain(page)
      chain = page.group_chain
      groups = Group.where(id: chain.flatten).index_by(&:id)
      chain.map { |ids| groups.values_at(*ids).compact }
    end

    def reader_columns = Reader.column_names
    def group_columns = Group.column_names

    # A group's subgroups, in the order asked for, then by position, as
    # Rails 2.3 added the default order after the one given.
    def subgroups(group, order:) = group.children.reorder(Arel.sql(order)).order(:position)

    def group_messages(group) = group.messages.to_a

    # Radiant's own tag of that name, which the reader's replaces on Page.
    def radiant_tag(name, tag)
      own = tag.globals.page.method("tag:#{name}").super_method
      raise Tags::TagError, "Radiant has no r:#{name} tag" unless own

      own.arity.zero? ? own.call : own.call(tag)
    end

    def allow_registration? = !!Radiant::Config["reader.allow_registration?"]
    def strip_tags(html) = ActionController::Base.helpers.strip_tags(html)
    def t(key, **values) = I18n.t(key, **values)
    def warn(message) = Rails.logger.warn(message)

    # A reader route, by its old name, such as :reader_login_url.
    def url(route, *args, **options)
      helpers = RadiantReader::Engine.routes.url_helpers
      unless helpers.respond_to?(route)
        raise NotYetAvailable, "#{route} isn't available yet: it comes with the reader's account pages"
      end

      helpers.public_send(route, *args, **options)
    end

    %i[all_readers query_readers pagination_parameters paginate all rails_page?].each do |name|
      define_method(name) do |*|
        raise NotYetAvailable, "#{name} isn't available yet: it comes with the reader's pages"
      end
    end
  end
end
