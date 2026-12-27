module RadiantReader
  # The reader's admin pages, at the old addresses, drawn among Radiant's
  # own routes (see the engine) so they use Radiant's admin layout and its
  # route helpers, as Radiant's admin pages do. Member routes answer any
  # method, as Rails 2's did.
  module AdminRoutes
    def self.draw(map)
      map.scope "admin", module: "radiant_reader/admin", as: "admin" do
        map.resources :readers, except: :show
        map.resource :reader_settings, controller: "reader_configuration"
      end

      map.scope "admin/readers", module: "radiant_reader/admin", as: "admin" do
        # Sending is a form only (Dean, 19 Dec 2026).
        map.resources :messages do
          map.get :tags, on: :collection
          map.get :preview, on: :member
          map.post :deliver, on: :member
        end
        map.resources :groups do
          map.get :remove, on: :member
          map.match :reorder, on: :member, via: :all
          map.resources :memberships
          map.resources :permissions
          map.resources :group_invitations
          map.resources :messages
        end
        # The ticks on a group's page send a form (Dean, 19 Dec 2026): they
        # were links that changed data.
        map.resources :memberships, only: %i[edit update] do
          map.post :toggle, on: :collection
        end
        map.resources :permissions, only: [] do
          map.post :toggle, on: :collection
        end
      end
    end
  end
end
