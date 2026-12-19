module RadiantReader
  module Admin
    # Membership ticks and roles on a group's page (GroupTicks).
    class MembershipsController < ::ApplicationController
      include GroupTicks

      def toggle
        @reader = Reader.find(params[:reader_id])
        membership = Membership.find_by(reader_id: @reader.id, group_id: @group.id)
        if membership
          membership.delete
          notice = "#{@reader.preferred_name} removed from group #{@group.name}"
        else
          Membership.find_or_create_by!(reader_id: @reader.id, group_id: @group.id)
          notice = "#{@reader.preferred_name} added to group #{@group.name}"
        end
        redraw("reader_holder_#{@reader.id}", "radiant_reader/admin/memberships/reader", notice, reader: @reader, group: @group)
      end

      # The role, edited in place.
      def edit
        @membership = @group.memberships.find(params[:id])
        render partial: "radiant_reader/admin/memberships/role_form", layout: !turbo_frame_request?
      end

      def update
        @membership = @group.memberships.find(params[:id])
        @membership.update!(params.require(:membership).permit(:role, :admin))
        respond_to do |format|
          format.turbo_stream do
            render turbo_stream: turbo_stream.replace("role_#{@membership.id}", partial: "radiant_reader/admin/memberships/role",
                                                                                 locals: { membership: @membership, group: @group })
          end
          format.html { redirect_to admin_group_url(@group), status: :see_other }
        end
      end
    end
  end
end
