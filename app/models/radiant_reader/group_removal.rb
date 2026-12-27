module RadiantReader
  # What goes when a group is deleted (Dean, 28 December 2026): the groups
  # below it, and the hold they all have on pages. A page whose only groups
  # go would open to more people, or to everyone, so it's unpublished
  # unless the reader.unpublish_private_pages? setting is off. So are the pages below it that
  # were private only because it was: a published page below a draft one can
  # still be opened.
  class GroupRemoval
    attr_reader :group

    # On unless it's been turned off, so a site without the setting is safe.
    def self.unpublish? = ::Radiant::Config["reader.unpublish_private_pages?"].to_s != "false"

    def initialize(group) = @group = group

    def ids = @ids ||= group.subtree.unscope(:order).pluck(:id)
    def below = @below ||= group.descendants.to_a
    def readers = Membership.where(group_id: ids).joins(:reader).distinct.count(:reader_id)

    # Published or not, those that would lose the groups nearest to them.
    def pages
      @pages ||= begin
        kept = Permission.where(permitted_type: "Page").where.not(group_id: ids).where(group_id: Group.unscoped.select(:id)).distinct.pluck(:permitted_id).to_set
        found = ::Page.where(id: Permission.where(permitted_type: "Page", group_id: ids).select(:permitted_id)).reject { kept.include?(_1.id) }
        level = found
        while level.any?
          level = ::Page.where(parent_id: level.map(&:id)).reject { |page| kept.include?(page.id) || found.include?(page) }
          found += level
        end
        found.sort_by(&:title)
      end
    end

    # Those people can open now.
    def open_pages = pages.reject { DRAFTS.include?(_1.status_id) }

    # Not saved as the page form would, so a page that wouldn't pass its
    # checks is closed too.
    def unpublish_pages
      ::Page.where(id: open_pages.map(&:id)).update_all(status_id: ::Status[:draft].id, updated_at: Time.current)
    end

    DRAFTS = [::Status[:draft].id, ::Status[:reviewed].id].freeze
    private_constant :DRAFTS
  end
end
