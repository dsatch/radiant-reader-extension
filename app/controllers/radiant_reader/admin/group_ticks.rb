module RadiantReader
  module Admin
    # What the membership and page ticks on a group's page share, from the
    # old MembershipsController and PermissionsController. A tick sends a
    # form; with Turbo it's answered with the tick, redrawn in place, as the
    # old Prototype script did, and without it by the group's page.
    # Admins only (Dean, 19 Dec 2026): the old ones needed any Radiant sign-in.
    module GroupTicks
      extend ActiveSupport::Concern

      included do
        include AdminPages
        before_action { @group = Group.find(params[:group_id]) }
      end

      def index = redirect_to(admin_group_url(@group))

      private

      def redraw(holder, partial, notice, **locals)
        respond_to do |format|
          format.turbo_stream { render turbo_stream: turbo_stream.update(holder, partial:, locals:) }
          format.html do
            flash[:notice] = notice
            redirect_to admin_group_url(@group), status: :see_other
          end
        end
      end
    end
  end
end
