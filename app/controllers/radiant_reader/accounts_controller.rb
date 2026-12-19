module RadiantReader
  # The old AccountsController: the directory and a reader's page,
  # registration, the dashboard, and the account and profile settings.
  #
  # Changes Dean decided (19 Dec 2026):
  # - The forms take only their own fields (Accounts.form_fields); the old
  #   pages saved any reader column posted.
  # - Changing the email address or password needs the current password.
  # - Subscription boxes change only the public groups they show.
  # - vCards are gone (decided 15 Dec), so the directory and a reader's
  #   page answer HTML and, for the directory, CSV.
  class AccountsController < ApplicationController
    before_action :check_registration_allowed, only: %i[new create]
    before_action :no_removing, only: %i[destroy]
    # Before the others, which need a reader: the old filters ended up in
    # this order, so a visitor was asked to sign in.
    before_action :require_reader, except: %i[new create]
    before_action :i_am_me, only: %i[show edit edit_profile]
    before_action :default_to_self, only: %i[show]
    before_action :restrict_to_self, only: %i[edit edit_profile update]
    before_action :get_readers_and_groups, only: %i[index show]
    before_action :require_reader_visibility
    before_action :ensure_groups_subscribable, only: %i[update create]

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

    def new
      if current_reader
        flash[:error] = t("reader_extension.already_logged_in")
        redirect_to(reader_url(current_reader)) and return
      end
      @reader = Reader.new
      session[:return_to] = request.referer
      session[:email_field] = @reader.generate_email_field_name
    end

    def edit
      expires_now
    end

    def edit_profile
      expires_now
    end

    def create
      @reader = Reader.new(reader_params.except("group_ids"))
      apply_groups(@reader)
      @reader.clear_password = reader_params["password"]

      unless Accounts.blank?(reader_params["email"])
        flash[:error] = t("reader_extension.please_avoid_spam_trap")
        @reader.email = ""
        @reader.errors.add(:trap, t("reader_extension.must_be_empty"))
        render(action: "new") and return
      end

      unless (@email_field = session[:email_field])
        flash[:error] = "please_use_form"
        redirect_to(new_reader_url) and return
      end

      @reader.email = scalar_param(@email_field)
      if @reader.valid?
        @reader.save!
        if Radiant::Config["reader.require_confirmation?"]
          @reader.send_activation_message
        else
          @reader.activate!
        end
        self.current_reader = @reader
        redirect_to reader_activation_url
      else
        @reader.email_field = session[:email_field]
        render action: "new"
      end
    end

    # Readers can't be removed here: no_removing sends the request to the
    # admin pages first. Rails 2 ran it without the action; Rails 8 needs one.
    def destroy; end

    def update
      fields = reader_params
      fields["clear_password"] = fields["password"] if fields.key?("password")
      if Accounts.needs_current_password?(@reader, fields) && !current_password_correct?(fields)
        render(action: "edit") and return
      end

      @reader.assign_attributes(fields.except("group_ids"))
      apply_groups(@reader)
      if @reader.save
        flash[:notice] = t("reader_extension.account_updated")
        redirect_to reader_dashboard_url
      elsif @reader.errors.include?(:photo_upload)
        # The photo field is on the profile form. Other failed profile saves
        # still show the account form, as before. The page's regions are
        # chosen by template, which would otherwise follow the action.
        @template_name = "edit_profile"
        render action: "edit_profile"
      else
        render action: "edit"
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

    def check_registration_allowed
      return if Radiant::Config["reader.allow_registration?"]

      flash[:error] = t("reader_extension.registration_disallowed")
      redirect_to reader_login_url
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

    def apply_groups(reader)
      ids = Accounts.subscribed_group_ids(reader.group_ids, Group.subscribable.pluck(:id), reader_params["group_ids"])
      reader.group_ids = ids if ids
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
