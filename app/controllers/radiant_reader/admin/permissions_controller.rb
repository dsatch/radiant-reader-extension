module RadiantReader
  module Admin
    # Page ticks on a group's page (GroupTicks). As before, a page's
    # permission is found and made by the page's own class name.
    class PermissionsController < ::ApplicationController
      include GroupTicks

      def toggle
        @page = ::Page.find(params[:page_id])
        if (permission = @group.permission_for(@page))
          permission.delete
          notice = "#{@page.title} released from group #{@group.name}"
        else
          @group.permissions.for(@page).first || @group.permissions.for(@page).create!
          notice = "#{@page.title} bound to group #{@group.name}"
        end
        redraw("page_holder_#{@page.id}", "radiant_reader/admin/permissions/page", notice, page: @page, group: @group)
      end
    end
  end
end
