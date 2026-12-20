module RadiantReader
  # Groups on Radiant's pages, from the old lib/grouped_page.rb. A page
  # with groups, or below a page with groups, is only for readers in one
  # of them (see Permissions for the rules and Dean's change of 16 Dec
  # 2026, that groups pass down to the pages below). Included in ::Page by
  # the engine. Adds, on top of Grouped:
  #
  #   page.group_chain, page.restricted?, page.inherited_groups,
  #   page.has_inherited_group?(group), page.group_is_inherited?(group),
  #   page.homegroup, and page.cache? false for a restricted page.
  #
  # The old page also counted inherited groups in page.group_ids; here
  # group_ids stays the page's own (the association's), and the chain
  # carries the rest.
  module GroupedPage
    extend ActiveSupport::Concern
    # Grouped comes first, so the page rules here take its place.
    include Grouped

    included do
      has_one :homegroup, foreign_key: "homepage_id", class_name: "RadiantReader::Group"
      prepend Caching
    end

    # The page's own group ids, then its parent's and so on to the top
    # page, as Permissions' page rules take them. One query.
    def group_chain
      pages = [self, *ancestors]
      ids = Permission.where(permitted_type: self.class.polymorphic_name, permitted_id: pages.map(&:id))
        .pluck(:permitted_id, :group_id)
      pages.map { |page| ids.filter_map { |pid, gid| gid if pid == page.id } }
    end

    def restricted? = Permissions.page_restricted?(group_chain)
    def visible_to?(reader) = Permissions.page_visible?(group_chain, reader&.group_ids, admin: !!reader&.is_admin?)

    # The restrictions a page takes from the pages above it, for the page
    # tree and page form: each restricted level's groups, nearest first. A
    # reader must be in one group of each (Dean, 20 Dec 2026). Taken from
    # group_chain, so a page of any type above counts, as on the site.
    def restrictions_from_above
      levels = group_chain.drop(1).reject(&:empty?)
      return [] if levels.empty?

      groups = Group.where(id: levels.flatten).index_by(&:id)
      levels.map { |ids| ids.uniq.filter_map { groups[_1] } }.reject(&:empty?)
    end

    # Restricted by its own groups or the pages above (the page tree's
    # Access column and the page form's flag), and who may see it, for the
    # column's hover text. The page's own groups are worded as before.
    def access_restricted? = groups.any? || restrictions_from_above.any?

    def access_title
      own = I18n.t("reader_extension.access_restricted_to", groups: groups.map(&:name).to_sentence) if groups.any?
      above = restrictions_from_above.map do |level|
        level.map(&:name).to_sentence(two_words_connector: " or ", last_word_connector: ", or ")
      end
      return own if above.empty?
      return I18n.t("reader_extension.access_restricted_from_above", groups: above.to_sentence) unless own

      "#{own}, #{I18n.t('reader_extension.access_restricted_within', groups: above.to_sentence)}"
    end

    # The groups of the pages above, for the group's page tree in admin.
    # As before, found by each page's own class name (Group.attached_to),
    # so a page of another type above misses them (see the README).
    def inherited_groups
      @inherited_groups ||= parent ? Group.attached_to(ancestors).to_a : []
    end

    def has_inherited_group?(group) = inherited_groups.include?(group)
    def group_is_inherited?(group) = has_inherited_group?(group) && !has_group?(group)

    # The public site's check (the old SiteController#find_page): :ok, or
    # why the reader can't see the page.
    def reader_access(reader)
      Permissions.page_access(group_chain, reader&.group_ids,
                              activated: !!reader&.activated?, admin: !!reader&.is_admin?)
    end

    module Caching
      # A restricted page isn't cached, so one reader's view isn't served
      # to another.
      def cache? = Permissions.page_cache?(super, group_chain)
    end
  end
end
