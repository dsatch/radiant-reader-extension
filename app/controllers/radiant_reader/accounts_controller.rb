module RadiantReader
  # The old AccountsController: the directory and a reader's page,
  # registration, the dashboard, and the account and profile settings.
  #
  # Changes Dean decided (19 Dec 2026):
  # - The forms take only their own fields (Accounts.form_fields).
  # - Changing the email address or password needs the current password.
  # - Subscription boxes change only the public groups they show.
  # - Registration, contact details and sign-in details are each one form,
  #   and the account page shows the contact details (26 Dec 2026). Another
  #   extension adds to them through the regions, and to what registering
  #   does by overriding the methods under "Registering" below.
  # - vCards are gone (decided 15 Dec), so the directory and a reader's
  #   page answer HTML and, for the directory, CSV.
  class AccountsController < ApplicationController
    before_action :check_registration_allowed, only: %i[new create]
    before_action :check_not_registered, only: %i[new create]
    before_action :no_removing, only: %i[destroy]
    # Before the others, which need a reader: the old filters ended up in
    # this order, so a visitor was asked to sign in.
    before_action :require_reader, except: %i[new create]
    before_action :i_am_me, only: %i[show edit edit_profile]
    before_action :default_to_self, only: %i[show]
    before_action :restrict_to_self, only: %i[edit edit_profile update]
    before_action :get_readers_and_groups, only: %i[index show]
    before_action :require_reader_visibility
    before_action :own_page_is_account, only: %i[show]
    before_action :ensure_groups_subscribable, only: %i[update create]

    # Asked for by script, a page comes without the layout, so the
    # registration form can be loaded into another page.
    layout -> { false if request.xhr? }

    helper_method :confirm_registration?

    def index
      respond_to do |format|
        format.html do
          set_expiry
          render template: "radiant_reader/readers/index"
        end
        format.csv do
          send_data Reader.csv_for(@readers), type: "text/csv; charset=utf-8; header=present", filename: "everyone.csv"
        end
      end
    end

    def show
      respond_to do |format|
        format.html do
          set_expiry
          render template: "radiant_reader/readers/show"
        end
      end
    end

    def dashboard
      expires_now
    end

    # The registration form is at one address, which the old one goes to.
    def new
      unless request.path.chomp("/") == registration_path
        flash.keep
        redirect_to registration_path and return
      end
      session[:return_to] = request.referer unless current_reader
      @reader = Reader.new
      @reader.email_field = email_field_name
      expires_now
    end

    def edit
      expires_now
    end

    def edit_profile
      expires_now
    end

    def create
      @reader = Reader.new(reader_params.except("group_ids"))
      @reader.clear_password = reader_params["password"] if keep_first_password?

      unless Accounts.blank?(reader_params["email"])
        flash.now[:error] = t("reader_extension.please_avoid_spam_trap")
        @reader.email = ""
        @reader.email_field = email_field_name
        @reader.errors.add(:trap, t("reader_extension.must_be_empty"))
        render(action: "new") and return
      end

      unless (@email_field = session[:email_field])
        flash[:error] = t("reader_extension.please_use_form")
        redirect_to(registration_path) and return
      end

      @reader.email = scalar_param(@email_field)
      @reader.email_field = @email_field
      if @reader.valid?
        render(action: "new", status: :too_many_requests) and return if registration_held_back?

        apply_groups(@reader)
        @reader.save!
        RegistrationLimits.count(request.remote_ip) unless may_register_others?
        session.delete(:email_field)
        session.delete(:registration_shown_at)
        registered(@reader)
      else
        render action: "new"
      end
    end

    # Readers can't be removed here: no_removing sends the request to the
    # admin pages first. Rails 2 ran it without the action; Rails 8 needs one.
    def destroy; end

    # Both forms, the contact details and the sign-in details, save here.
    # One with mistakes is shown again.
    def update
      fields = reader_params
      form = Accounts.sign_in_fields?(fields) ? "edit" : "edit_profile"
      if Accounts.needs_current_password?(@reader, fields) && !current_password_correct?(fields)
        render_form(form) and return
      end

      # An admin user's password changes with the reader's only when the
      # current password given is theirs too. After an emailed reset it isn't.
      @reader.keep_user_password = !@reader.user_password?(params.dig(:reader, :current_password).to_s)
      @reader.assign_attributes(fields.except("group_ids"))
      if @reader.valid?
        apply_groups(@reader)
        @reader.save!
        flash[:notice] = t("reader_extension.account_updated")
        redirect_to reader_dashboard_url
      else
        render_form(form)
      end
    end

    protected

    # As before, this checks a setting nothing sets, so the directory is
    # never cached.
    def set_expiry
      if Radiant.config["directory.visibility"] == "public"
        expires_in 1.day, public: true
      else
        expires_now
      end
    end

    def i_am_me
      params[:id] = current_reader.id if current_reader && params[:id] == "me"
    end

    def default_to_self
      params[:id] ||= current_reader.id
    end

    def restrict_to_self
      flash[:error] = t("reader_extension.cannot_edit_others") if params[:id] && params[:id].to_s != current_reader.id.to_s
      @reader = current_reader
    end

    def no_removing
      flash[:error] = t("reader_extension.cannot_delete_readers")
      redirect_to "/admin/readers" # admin_readers_url, once the admin pages are ported
    end

    # Someone signed in has an account already, unless they may register
    # others.
    def check_not_registered
      return if performed? || !current_reader || may_register_others?

      flash[:error] = t("reader_extension.already_logged_in")
      redirect_to reader_dashboard_url
    end

    def check_registration_allowed = registration_open? || registration_closed

    # Registering: what another extension can change.

    def registration_open? = !!Radiant::Config["reader.allow_registration?"]

    def registration_closed
      flash[:error] = t("reader_extension.registration_disallowed")
      redirect_to reader_login_url
    end

    # Whether the reader signed in may register other people.
    def may_register_others? = false

    # Whether a new reader is sent the activation message, rather than
    # being activated at once.
    def confirm_registration? = !!Radiant::Config["reader.require_confirmation?"]

    # Whether a new reader's welcome message can include their password, as
    # before.
    def keep_first_password? = true

    # Whether a registration that's otherwise right is refused for now, as
    # a bot's might be (RegistrationLimits). Someone who was only quick can
    # send the form again.
    def registration_held_back?
      return false if may_register_others?

      reason = if RegistrationLimits.too_quick?(session[:registration_shown_at]) then "registration_too_quick"
               elsif RegistrationLimits.reached?(request.remote_ip) then "registration_limit_reached"
               end
      return false unless reason

      logger.warn "Registration held back: #{reason}"
      flash.now[:error] = t("reader_extension.#{reason}")
      true
    end

    # What's done once a new reader is saved.
    def registered(reader)
      confirm_registration? ? reader.send_activation_message : reader.activate!
      self.current_reader = reader
      redirect_to registered_path
    end

    # Where a new reader goes: their account page, which asks them to
    # confirm their email address (Dean, 26 Dec 2026).
    def registered_path = reader_dashboard_url

    # Sets the reader's groups from the form, once the rest of it is right.
    def apply_groups(reader)
      ids = Accounts.subscribed_group_ids(reader.group_ids, Group.subscribable.pluck(:id), reader_params["group_ids"])
      reader.group_ids = ids if ids
    end

    # Without a directory nobody else sees a reader's page, so their own is
    # the account page.
    def own_page_is_account
      redirect_to reader_dashboard_url if !performed? && @reader == current_reader && !helpers.directory?
    end

    private

    def reader_params
      @reader_params ||= begin
        posted = params[:reader]
        if posted.respond_to?(:permit)
          posted.permit(*Accounts.form_fields(Radiant::Config), group_ids: []).to_h
        else
          {}
        end
      end
    end

    # The form's own check, as the old require_password did, which nothing
    # called: a wrong current password is flashed and marked on the field,
    # with any other errors in the form.
    def current_password_correct?(fields)
      return true if @reader.valid_password?(params.dig(:reader, :current_password).to_s)

      @reader.assign_attributes(fields.except("group_ids"))
      @reader.valid?
      flash.now[:error] = t("reader_extension.password_incorrect")
      @reader.errors.add(:current_password, t("reader_extension.current_password_wrong"))
      false
    end

    # The email field's name on the registration form, which only this
    # session knows, noting when the form was first shown. It stays the same until they've registered, so a form
    # open in another tab still works.
    def email_field_name
      session[:registration_shown_at] ||= Time.now.to_i
      session[:email_field] ||= Reader.new.generate_email_field_name
    end

    # The page's regions are chosen by template, which would otherwise
    # follow the action.
    def render_form(name)
      @template_name = name
      render action: name
    end

    def get_readers_and_groups
      @readers = Reader.enabled.visible_to(current_reader)
      @groups = current_reader.groups
      @reader = Reader.find(params[:id]) if params[:id]
    end

    # More useful than a 404, as before.
    def require_reader_visibility
      return unless @reader && !@reader.visible_to?(current_reader)

      raise ReaderError::AccessDenied, "You do not have permission to see that person."
    end

    def ensure_groups_subscribable
      Array(reader_params["group_ids"]).reject(&:blank?).each do |id|
        next if Group.find(id).public?

        raise ReaderError::AccessDenied, "One of those groups is not public and does not accept subscriptions."
      end
    end
  end
end
