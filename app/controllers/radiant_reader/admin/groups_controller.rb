module RadiantReader
  module Admin
    # Reader groups in Radiant's admin, from the old Admin::GroupsController:
    # the tree, new, edit, delete, a group's page, and putting its subgroups
    # in order. Every page needs an admin; reordering didn't before (Dean,
    # 19 Dec 2026). The list's Remove link goes to a page that says what
    # goes with the group, and asks (Dean, 28 December 2026).
    class GroupsController < ::Admin::ResourceController
      include AdminPages

      model_class Group
      paginate_models
      # Radiant's list of actions that load the group, with show.
      before_action :load_model, only: %i[new create edit update remove destroy show]

      def show = render(:show)

      def remove = @removal = GroupRemoval.new(@group)

      # GET: the subgroups to drag into order. POST: their ids, in order,
      # as sort_order ("3,1,2").
      def reorder
        if request.post?
          sort_order = params[:sort_order].to_s.split(",").filter_map { |i| Integer(i, exception: false) }
          sort_order.each_with_index { |id, index| Group.update(id, position: index) }
          redirect_to admin_groups_url, status: :see_other
        else
          @group = Group.find(params[:id])
          @children = @group.children
        end
      end

      private

      # The tree comes from Group.arrange in the view.
      def load_models; end

      # A new group can be made under another: /new?parent_id=3.
      def load_model
        self.model = params[:id] ? model_class.find(params[:id]) : model_class.new(parent_id: params[:parent_id])
      end
    end
  end
end
