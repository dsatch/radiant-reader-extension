module RadiantReader
  # A group of readers, from the old app/models/group.rb. The rules (slug,
  # checks, tree, menus) are in RadiantReader::Groups; this class finds and
  # saves. The tree is the old ancestry column, kept without the ancestry
  # gem.
  # Its pages and page_permissions come from GroupedPage, through
  # define_retrieval_methods.
  class Group < ActiveRecord::Base
    # Radiant's models, which the reader links to.
    belongs_to :created_by, class_name: "::User", optional: true
    belongs_to :updated_by, class_name: "::User", optional: true
    belongs_to :homepage, class_name: "::Page", optional: true

    has_many :permissions, dependent: :destroy
    has_many :memberships
    has_many :readers, -> { distinct }, through: :memberships

    default_scope { order(:position) }

    scope :with_home_page, -> { where.not(homepage_id: nil).includes(:homepage) }
    scope :subscribable, -> { where(public: true) }
    scope :unsubscribable, -> { where(public: false) }
    scope :find_these, ->(ids) { where(id: [ids].flatten.compact) }
    # Was Group.except, which now means something else in Rails; Rails'
    # own excluding does the same for records. This takes groups or ids.
    scope :except_groups, ->(groups) { where.not(id: [groups].flatten.compact.map { _1.try(:id) || _1 }) }
    scope :containing, ->(reader) { joins(:memberships).where(memberships: { reader_id: reader.id }).distinct }
    scope :attached_to, lambda { |objects|
      pairs = objects.map { |o| Permission.where(permitted_type: Permission.stored_type(o), permitted_id: o.id) }
      where(id: pairs.inject { |all, one| all.or(one) }&.select(:group_id) || none)
    }

    before_validation { self.slug = Groups.slug(slug:, name:) }
    validate do
      others = self.class.unscoped.where.not(id:)
      Groups.errors(self, name_taken: others.exists?(name:), slug_taken: others.exists?(slug:)).each do |field, error, options|
        errors.add(field, error, **options)
      end
    end
    before_update :move_descendants, if: :ancestry_changed?
    before_destroy :destroy_descendants
    # First, while the groups' pages can still be found.
    before_destroy :unpublish_private_pages, prepend: true

    # Who sees which groups, by the reader.directory_visibility setting.
    def self.visible_to(reader = nil)
      case Groups.directory(::Radiant::Config["reader.directory_visibility"], reader && reader.group_ids)
      when :all then all
      when :viewers_groups then where(id: reader.group_ids)
      else none
      end
    end

    def visible_to?(reader = nil) = self.class.visible_to(reader).exists?(id)

    # For each grouped model (see Grouped), from the old
    # define_retrieval_methods: Permission.for_<plural>, and on a group,
    # <singular>_permissions and <plural>, such as group.messages.
    def self.define_retrieval_methods(klass)
      singular = klass.model_name.element
      plural = singular.pluralize
      Permission.scope :"for_#{plural}", -> { where(permitted_type: klass.polymorphic_name) }
      define_method(:"#{singular}_permissions") { permissions.public_send(:"for_#{plural}") }
      define_method(plural) { klass.find_these(public_send(:"#{singular}_permissions").map(&:permitted_id)) }
    end

    # Group.arrange: the groups (or a relation's) as a nested hash.
    def self.arrange = Groups.arrange(all.to_a)

    def members = readers
    def admit(reader) = readers << reader

    # A group's welcome goes to an activated reader, and only when the group
    # has its own group_welcome message (Groups.welcome).
    def send_welcome_to(reader)
      return unless reader.activated?

      message = Message.belonging_to(self).for_function("group_welcome").first
      message&.sent_for = self
      Groups.welcome(reader_activated: true, group_welcome_message: message)&.deliver_to(reader)
    end
    def url = homepage&.url
    def filename = Groups.filename(self)
    def permission_for(object) = permissions.find_by(permitted_type: Permission.stored_type(object), permitted_id: object.id)
    def membership_for(reader) = memberships.find_by(reader_id: reader.id)

    # The tree, as the ancestry gem gave it.

    def ancestor_ids = Groups.ancestor_ids(ancestry)
    def parent_id = Groups.parent_id(ancestry)
    def root_id = Groups.root_id(id, ancestry)
    def root? = Groups.root?(ancestry)
    def depth = Groups.depth(ancestry)
    def child_ancestry = Groups.child_ancestry(id, ancestry_in_database)

    def parent_id=(parent_id)
      self.parent = parent_id.presence && self.class.unscoped.find(parent_id)
    end

    def parent=(parent)
      self.ancestry = parent && Groups.ancestry_under(parent.id, parent.ancestry_in_database)
    end

    def parent = parent_id && self.class.unscoped.find_by(id: parent_id)
    def root = root_id == id ? self : self.class.unscoped.find_by(id: root_id)
    def ancestors = self.class.where(id: ancestor_ids)
    def path = self.class.where(id: ancestor_ids + [id])
    def children = self.class.where(ancestry: child_ancestry)
    def descendants = self.class.where(ancestry: child_ancestry).or(self.class.where("ancestry LIKE ?", "#{child_ancestry}/%"))
    def subtree = self.class.where(id:).or(descendants)

    private

    def move_descendants
      old_child_ancestry = Groups.child_ancestry(id, ancestry_in_database)
      self.class.unscoped.where(ancestry: old_child_ancestry)
        .or(self.class.unscoped.where("ancestry LIKE ?", "#{old_child_ancestry}/%")).each do |descendant|
        moved = Groups.moved_ancestry(descendant.ancestry, old_child_ancestry:, id:, new_ancestry: ancestry)
        descendant.update_column(:ancestry, moved)
      end
    end

    def unpublish_private_pages
      GroupRemoval.new(self).unpublish_pages if GroupRemoval.unpublish? && !@destroying_as_descendant
    end

    # As the ancestry gem did: every group below is destroyed, each without
    # its own tree callbacks, since this already reaches them all.
    def destroy_descendants
      return if @destroying_as_descendant || Groups::ORPHAN_STRATEGY != :destroy

      descendants.unscope(:order).each do |descendant|
        descendant.instance_variable_set(:@destroying_as_descendant, true)
        descendant.destroy
      end
    end
  end
end
