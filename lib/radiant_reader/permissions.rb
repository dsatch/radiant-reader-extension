module RadiantReader
  # The group permission rules, moved from the old GroupedModel and
  # GroupedPage modules, the Permission model and the site controller's
  # page check (lib/grouped_model.rb, lib/grouped_page.rb,
  # app/models/permission.rb, lib/site_controller_extensions.rb), so they
  # run without Rails.
  #
  # A permission ties a group to a record (a page, a message or anything
  # else with groups). It's passed in as anything with group_id,
  # permitted_type and permitted_id. Unchanged apart from where noted.
  module Permissions
    module_function

    # A record's groups: the group ids of its permissions, in their order.
    # The record is found by its base class (Page for every page type), as
    # Rails stored and read it. A group with two permissions on the same
    # record appears twice, as before.
    def group_ids(permissions, type:, id:)
      permissions.select { _1.permitted_type == type && _1.permitted_id == id }.map(&:group_id)
    end

    # Whether a reader may see a record: anyone when it has no groups;
    # otherwise a signed-in reader who is an admin or shares a group.
    # reader_group_ids: the reader's groups, or nil when nobody's signed in.
    def visible?(record_group_ids, reader_group_ids, admin: false)
      return true if record_group_ids.empty?
      return false if reader_group_ids.nil?
      return true if admin

      (reader_group_ids & record_group_ids).any?
    end

    # Whether a record is listed for a reader (the visible_to lists): it
    # has no groups, or the reader shares one. Unlike visible?, being an
    # admin doesn't count here, as before.
    def listed?(record_group_ids, reader_group_ids)
      record_group_ids.empty? || (reader_group_ids || []).intersect?(record_group_ids)
    end

    def restricted?(record_group_ids) = record_group_ids.any?
    def reader_visible?(record_group_ids) = record_group_ids.empty?

    # A restricted record isn't cached.
    def cache?(cacheable, record_group_ids) = cacheable && !restricted?(record_group_ids)

    # Pages. One change: a page is protected by its own groups and those
    # of every page above it, so a page below a members-only page is
    # members-only too (Dean, 16 Dec 2026). A reader must be in one of the
    # groups at each level that has groups, so a Council page below a
    # members-only page is for Council members who are members (Dean,
    # 20 Dec 2026; at first any of the groups let a reader in). The old
    # site went by the page's own groups alone, so pages below a
    # restricted page were public unless they had groups of their own.
    # chain: each page's own group ids, from the page up to the top:
    # [own, parent's, grandparent's, ...].

    def page_visible?(chain, reader_group_ids, admin: false)
      return true unless page_restricted?(chain)
      return false if reader_group_ids.nil?
      return true if admin

      page_missing_group_ids(chain, reader_group_ids).empty?
    end

    def page_listed?(chain, reader_group_ids) = page_missing_group_ids(chain, reader_group_ids || []).empty?

    # The groups of each level of the chain the reader isn't in any group
    # of, each once: what the reader would need to join.
    def page_missing_group_ids(chain, reader_group_ids)
      chain.reject { |level| level.empty? || (reader_group_ids || []).intersect?(level) }.flatten.uniq
    end
    def page_restricted?(chain) = restricted?(page_group_ids(chain))
    def page_reader_visible?(chain) = reader_visible?(page_group_ids(chain))
    def page_cache?(cacheable, chain) = cache?(cacheable, page_group_ids(chain))

    # The public site's check before showing a page: :ok, or
    # :login_required, :activation_required or :access_denied, in that
    # order, as before.
    def page_access(chain, reader_group_ids, activated: false, admin: false)
      return :ok unless page_restricted?(chain)
      return :login_required if reader_group_ids.nil?
      return :activation_required unless activated
      return :access_denied unless page_visible?(chain, reader_group_ids, admin:)

      :ok
    end

    # The record's group when it has exactly one, else nil.
    def single_group_id(record_group_ids) = record_group_ids.length == 1 ? record_group_ids.first : nil

    # Who a record's messages go to: :all readers when it has no groups,
    # else [:in_groups, ids].
    def permitted_readers(record_group_ids) = record_group_ids.any? ? [:in_groups, record_group_ids] : :all

    # Adding a group to a record, unless it's already there.
    def permit(record_group_ids, group_id) = record_group_ids.include?(group_id) ? record_group_ids : record_group_ids + [group_id]

    # The group list field on edit forms: ids joined by commas, read back
    # by splitting on a comma and any spaces after it. An empty list
    # clears the groups.
    def group_id_list(record_group_ids) = record_group_ids.join(",")
    def parse_group_id_list(text) = text.split(/,\s*/)

    # A page's groups with those of the pages above it, each once, in
    # chain order (the old group_ids, which gathered them recursively).
    def page_group_ids(chain) = chain.flatten.uniq
    def inherited_group_ids(chain) = chain.drop(1).flatten.uniq

    # The groups attached to any of the given records (Group.attached_to),
    # each [type, id]. As before, the type is the record's own class name,
    # so a page of another type (such as an ArchivePage) matches nothing,
    # since its permissions are stored as Page.
    def attached_group_ids(permissions, records)
      permissions.select { |p| records.any? { |type, id| p.permitted_type == type && p.permitted_id == id } }.map(&:group_id).uniq
    end

    # The admin permissions screen: a page's inherited groups are those
    # attached to its ancestors, each [class name, id], with
    # attached_group_ids' type rule. The top page has none.
    def inherited_groups(permissions, ancestors) = attached_group_ids(permissions, ancestors)

    def inherited_group?(inherited_group_ids, group_id) = inherited_group_ids.include?(group_id)
    def group_inherited?(inherited_group_ids, own_group_ids, group_id) = inherited_group?(inherited_group_ids, group_id) && !own_group_ids.include?(group_id)

    # The admin toggle for a group on a page finds and makes permissions by
    # the page's own class name, not Page. So for a page of another type it
    # makes a permission the page's groups never see. Kept as before.
    def permission_for(permissions, group_id, class_name, id)
      permissions.find { _1.group_id == group_id && _1.permitted_type == class_name && _1.permitted_id == id }
    end
  end
end
