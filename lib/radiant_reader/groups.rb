require "stringex_lite"

module RadiantReader
  # The reader group rules, moved from the old Group and Membership models
  # (app/models/group.rb, app/models/membership.rb) and the ancestry gem
  # (1.2.4) they used for the group tree, so they run without Rails. A
  # group is passed in as anything with the old columns (id, name, slug,
  # ancestry, position); finding and saving are left to the Rails layer.
  #
  # Unchanged apart from where noted. The tree keeps ancestry's format:
  # the ancestry column holds the ids from the root down, joined by /,
  # and is nil for a top-level group.
  module Groups
    ANCESTRY_FORMAT = /\A[0-9]+(\/[0-9]+)*\Z/

    module_function

    def blank?(value) = Accounts.blank?(value)

    # A slug from a group's name, as the old String#slugify (from Radiant's
    # string extensions) made it, but with today's stringex rather than
    # 1.3.3 (Dean, 16 Dec 2026). The two agree on ordinary names; they
    # differ on dotted names, money and rare symbols.
    def slugify(name) = name.to_s.remove_formatting.downcase.replace_whitespace("-").collapse("-")

    # Before saving: a group without a slug (nil, not just blank) gets one
    # from its name. The old model raised an error when the name was nil
    # too; that now leaves the slug nil, for the checks to report.
    def slug(slug:, name:) = (slug.nil? && !name.nil?) ? slugify(name) : slug

    # The checks on saving a group, in the old order, as [field, error,
    # options] (field :base for a message about the whole group).
    # name_taken and slug_taken: another group has the same name or slug,
    # compared case-sensitively as before.
    def errors(group, name_taken:, slug_taken:)
      errors = []
      ancestry = group.ancestry
      errors << [:ancestry, :invalid, {}] if !ancestry.nil? && !ancestry.to_s.match?(ANCESTRY_FORMAT)
      if group.id && ancestor_ids(ancestry).include?(group.id)
        errors << [:base, "Group cannot be a descendant of itself.", {}]
      end
      errors << [:name, :blank, {}] if blank?(group.name)
      errors << [:slug, :blank, {}] if blank?(group.slug)
      errors << [:name, :taken, {}] if name_taken
      errors << [:slug, :taken, {}] if slug_taken
      errors
    end

    # The tree.

    def ancestor_ids(ancestry) = ancestry.to_s.split("/").map(&:to_i)
    def parent_id(ancestry) = ancestor_ids(ancestry).last
    def root_id(id, ancestry) = ancestor_ids(ancestry).first || id
    def root?(ancestry) = blank?(ancestry)
    def depth(ancestry) = ancestor_ids(ancestry).size

    # The ancestry a group's children have, from the group's saved
    # ancestry. A group must be saved before it can have children.
    def child_ancestry(id, saved_ancestry)
      raise ArgumentError, "No child ancestry for new record. Save record before performing tree operations." if id.nil?

      blank?(saved_ancestry) ? id.to_s : "#{saved_ancestry}/#{id}"
    end

    # The ancestry for a group placed under parent (id and saved
    # ancestry), or nil to make it top level.
    def ancestry_under(parent_id, parent_saved_ancestry)
      parent_id.nil? ? nil : child_ancestry(parent_id, parent_saved_ancestry)
    end

    def child?(ancestry, of_child_ancestry) = ancestry == of_child_ancestry

    # Whether a group is below another: its ancestry is the other's child
    # ancestry or starts with it and a /.
    def descendant?(ancestry, of_child_ancestry)
      !ancestry.nil? && (ancestry == of_child_ancestry || ancestry.start_with?("#{of_child_ancestry}/"))
    end

    # When a saved group moves, each group below it gets a new ancestry:
    # the group's old child ancestry at the start is replaced by its new
    # one. Only done when the move is valid.
    def moved_ancestry(descendant_ancestry, old_child_ancestry:, id:, new_ancestry:)
      descendant_ancestry.gsub(/^#{old_child_ancestry}/, blank?(new_ancestry) ? id.to_s : "#{new_ancestry}/#{id}")
    end

    # Deleting a group deletes every group below it too (ancestry's
    # default, which the old model kept). Their memberships are left in
    # place, as before; their permissions go with them.
    ORPHAN_STRATEGY = :destroy

    # Group.arrange: the groups as a nested hash, {group => {child =>
    # {...}}}. groups is every group in the order the database gives them;
    # they're sorted top-level first, then by ancestry as a string, as
    # before. Note that this order ignores position: the old views sorted
    # children by position (see by_position) but not the top level, and
    # the group menus didn't sort at all.
    def arrange(groups)
      sorted = groups.each_with_index.sort_by { |g, i| [g.ancestry.nil? ? 0 : 1, g.ancestry.to_s, i] }.map(&:first)
      sorted.each_with_object({}) do |group, arranged|
        point = ancestor_ids(group.ancestry).inject(arranged) do |level, ancestor_id|
          level.find { |parent, _| parent.id == ancestor_id }&.last || level
        end
        point[group] = {}
      end
    end

    # The children as the old views listed them: by position, as a
    # number (a missing position counts as 0). Ties keep their order.
    def by_position(groups) = groups.each_with_index.sort_by { |g, i| [g.position.to_i, i] }.map(&:first)

    # The group menus: each group's name, indented with ". " per level,
    # and its id, in arrange's order. except_id leaves a group out, with
    # everything below it (the parent menu, so a group can't go under
    # itself).
    def options_from_tree(tree, except_id: nil, depth: 0)
      tree.each_with_object([]) do |(group, children), options|
        next if !except_id.nil? && group.id == except_id

        options << [(". " * depth) + group.name, group.id]
        options.concat(options_from_tree(children, except_id:, depth: depth + 1)) if children.any?
      end
    end

    # Who sees which groups, by the reader.directory_visibility setting:
    # :all, :none, or :viewers_groups for the viewer's own groups.
    def directory(visibility, viewer_group_ids)
      case visibility
      when "public" then :all
      when "private" then viewer_group_ids ? :all : :none
      when "grouped" then viewer_group_ids&.any? ? :viewers_groups : :none
      else :none
      end
    end

    # Whether a viewer sees a group. viewer_group_ids: the viewer's group
    # ids, or nil when nobody's signed in.
    def visible?(visibility, group_id, viewer_group_ids)
      case directory(visibility, viewer_group_ids)
      when :all then true
      when :viewers_groups then viewer_group_ids.include?(group_id)
      else false
      end
    end

    def filename(group) = group.name.downcase.gsub(/\W/, "_")

    # A group's welcome goes to a reader who's activated, and only when the
    # group has its own group_welcome message. Gives that message or nil.
    def welcome(reader_activated:, group_welcome_message:) = reader_activated ? group_welcome_message : nil

    # A group's members and a reader's groups list each once, however
    # many memberships join them. (Admitting a reader twice made a second
    # membership, as before.)
    def distinct(records) = records.uniq { _1.id }
  end
end
