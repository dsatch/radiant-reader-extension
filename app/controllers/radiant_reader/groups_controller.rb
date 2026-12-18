module RadiantReader
  # The old GroupsController: a signed-in reader's groups, and a group's
  # members, as a page or a CSV file. vCards are gone (Dean, 15 Dec 2026).
  class GroupsController < ApplicationController
    before_action :require_reader
    before_action :get_group_or_groups
    before_action :require_group_visibility, only: %i[show]

    def index; end

    def show
      @readers = @group.readers.to_a.uniq
      respond_to do |format|
        format.html
        format.csv do
          send_data Reader.csv_for(@readers), type: "text/csv; charset=utf-8; header=present", filename: "#{@group.filename}.csv"
        end
      end
    end

    private

    def get_group_or_groups
      @groups = current_reader.groups
      @group = Group.find(params[:id]) if params[:id]
    end

    def require_group_visibility
      return unless @group && !@group.visible_to?(current_reader) # @groups is a smaller set

      raise ReaderError::AccessDenied, "That group is not public and you are not in it."
    end
  end
end
