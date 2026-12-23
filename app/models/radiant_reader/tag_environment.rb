module RadiantReader
  # What the reader's Radius tags (RadiantReader::Tags) need from Rails, for
  # one page being rendered. See Tags for the list.
  #
  # On a site page, the page carries its request, and the request its
  # controller: the reader signed in, the site's address for links and
  # the page number come from them, as the old tags had them from the
  # controller. An email has no request, so nobody is signed in and links
  # take the host they're given.
  class TagEnvironment
    def initialize(page)
      @page = page
    end

    def request = @page.respond_to?(:request) ? @page.request : nil
    def controller = request&.controller_instance

    # The reader signed in, as the reader's controllers find them (a
    # protected method there, like the old one).
    def current_reader
      controller.respond_to?(:current_reader, true) ? controller.send(:current_reader) : nil
    end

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

    # From the site.host setting, with or without its http:// or https://.
    def site_address
      host = Radiant::Config["site.host"].presence || "www.example.com"
      host.match?(%r{\Ahttps?://}i) ? host : "http://#{host}"
    end

    def strip_tags(html) = ActionController::Base.helpers.strip_tags(html)
    def t(key, **values) = I18n.t(key, **values)
    def warn(message) = Rails.logger.warn(message)

    # A reader route, by its old name, such as :reader_login_url. On a
    # site page, a full address is on the site's host, as the request
    # has it.
    def url(route, *args, **options)
      helpers = RadiantReader::Engine.routes.url_helpers
      raise Tags::TagError, "there's no reader route #{route}" unless helpers.respond_to?(route)

      if request && route.to_s.end_with?("_url") && !options.key?(:host)
        options = { host: request.host_with_port, protocol: request.protocol }.merge(options)
      end
      helpers.public_send(route, *args, **options)
    end

    # Readers: every reader, as the old Reader.scoped({}), then in a
    # group, ordered (order is checked against the columns by the tags),
    # limited and offset as asked.
    def all_readers = Reader.all

    def query_readers(readers, group:, order:, limit:, offset:)
      readers = readers.in_any_group([group]) if group
      readers = readers.reorder(Arel.sql(order))
      readers = readers.limit(limit) if limit
      readers = readers.offset(offset) if offset
      readers
    end

    # The page's paging, as Radiant's SiteController sets it (the page
    # number and how many to a page), or the controller's, or page 1.
    def pagination_parameters
      params = @page.respond_to?(:pagination_parameters) ? @page.pagination_parameters : nil
      params ||= controller.send(:pagination_parameters) if controller.respond_to?(:pagination_parameters, true)
      params = (params || {}).to_h.symbolize_keys.slice(:page, :per_page)
      { page: params[:page].presence || 1, per_page: params[:per_page].presence || Radiant::Config["pagination.per_page"] || 20 }
    end

    def paginate(readers, options) = readers.paginate(page: options[:page], per_page: options[:per_page].to_i)
    def all(readers) = readers.to_a

    # One of the gem's assets, such as reader.css, at the address the
    # site's asset server (Radiant's Propshaft) gives it.
    def asset_path(name) = ActionController::Base.helpers.asset_path(name)

    # A page made from a Rails view, such as a reader's account pages.
    def rails_page?(page) = defined?(::RailsPage) && page.is_a?(::RailsPage)
  end
end
