module RadiantReader
  module Admin
    # Readers in Radiant's admin, from the old Admin::ReadersController.
    class ReadersController < ::Admin::ResourceController
      include AdminPages

      model_class Reader
      paginate_models

      # A reader made here is activated at once, which sends the welcome
      # messages, as before.
      def create
        model.update!(permitted_resource_params)
        model.clear_password = params[:reader][:password] if params[:reader] && params[:reader][:password]
        model.activate!
        flash[:notice] = t("reader_extension.reader_saved")
        response_for :create
      end

      private

      def load_models
        base_scope = model_class
        if params["names_equal"]
          self.models = base_scope.where("surname = forename")
        else
          base_scope = base_scope.search(params["q"]) if params["q"]
          self.models = paginated? ? base_scope.paginate(pagination_parameters) : base_scope.all
        end
      end
    end
  end
end
