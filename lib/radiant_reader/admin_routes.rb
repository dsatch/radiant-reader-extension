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
        map.resources :messages do
          map.match :preview, on: :member, via: :all
          map.match :deliver, on: :member, via: :all
        end
        map.resources :groups do
          map.match :reorder, on: :member, via: :all
          map.resources :memberships
          map.resources :permissions
          map.resources :group_invitations
          map.resources :messages
        end
        map.resources :memberships, only: %i[edit update] do
          map.match :toggle, on: :member, via: :all
        end
        map.resources :permissions, only: [] do
          map.match :toggle, on: :member, via: :all
        end
      end
    end
  end
end
