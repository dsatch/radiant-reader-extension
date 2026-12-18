module RadiantReader
  # Groups for any model, from the old lib/grouped_model.rb (has_groups).
  # A grouped record is visible only to readers in one of its groups,
  # through the permissions table. Including it gives:
  #
  #   widget.groups, widget.permit(group), widget.visible_to?(reader)
  #   Widget.visible_to(reader), Widget.belonging_to(group),
  #   Widget.ungrouped, Widget.grouped, Widget.find_these(ids)
  #   group.widgets, group.widget_permissions
  #
  # The rules are in RadiantReader::Permissions. Records are stored under
  # their polymorphic_name, which for the reader's own models is the old
  # class name (such as "Message"), so existing permissions still match.
  module Grouped
    extend ActiveSupport::Concern

    included do
      has_many :permissions, as: :permitted, dependent: :destroy, class_name: "RadiantReader::Permission"
      accepts_nested_attributes_for :permissions
      has_many :groups, through: :permissions, class_name: "RadiantReader::Group"

      scope :visible_to, lambda { |reader|
        ids = reader&.is_grouped? ? reader.group_ids : []
        where.not(id: permitted_ids).or(where(id: permitted_ids(ids)))
      }
      scope :ungrouped, -> { where.not(id: permitted_ids) }
      scope :grouped, -> { where(id: permitted_ids) }
      scope :belonging_to, ->(group) { where(id: permitted_ids([group.id])) }
      scope :find_these, ->(ids) { where(id: ids || []) }

      Group.define_retrieval_methods(self)
    end

    class_methods do
      # The ids of this model's records with a permission (for any group,
      # or for one of group_ids), as a subquery.
      def permitted_ids(group_ids = nil)
        permissions = Permission.where(permitted_type: polymorphic_name)
        permissions = permissions.where(group_id: group_ids) if group_ids
        permissions.select(:permitted_id)
      end
    end

    def visible_to?(reader)
      Permissions.visible?(group_ids, reader&.group_ids, admin: !!reader&.is_admin?)
    end

    # The record's group, when it has exactly one.
    def group = Permissions.single_group_id(group_ids) && groups.first
    def reader_visible? = Permissions.reader_visible?(group_ids)
    def has_group?(group) = groups.include?(group)
    def permit(group) = (groups << group unless has_group?(group))

    # Everyone in the record's groups, or every reader when it has none.
    def permitted_readers = groups.any? ? Reader.in_any_group(groups) : Reader.all

    def group_id_list = Permissions.group_id_list(group_ids)
    def group_id_list=(ids)
      self.groups = Group.find_these(Permissions.parse_group_id_list(ids))
    end
  end
end
