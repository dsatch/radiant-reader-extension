require "csv"

module RadiantReader
  module Admin
    # Inviting people into a group from a pasted list, from the old
    # Admin::GroupInvitationsController: the list, a preview to check and
    # correct, then readers already here are added to the group and sent
    # its welcome, and new ones are made and sent its invitation.
    #
    # Changes Dean decided (19 Dec 2026): admins only (any Radiant sign-in
    # would do); one notice with the counts (it repeated itself for each
    # new reader); a new reader that can't be saved, such as one whose
    # email is taken, is skipped and named in the notice, where it crashed
    # the page after the rows before it were saved and emailed; a list that
    # can't be read shows an error on the form instead of crashing; and new
    # readers take only the preview's fields.
    class GroupInvitationsController < ::ApplicationController
      include AdminPages

      FIELDS = %i[honorific forename surname email phone post_organisation].freeze

      before_action { @group = Group.find(params[:group_id]) }

      def index = redirect_to(admin_group_url(@group))
      def new = render(:new)

      def create
        if params[:invite_reader] || params[:import_reader]
          invite
        elsif params[:readerlist] && (@readers = readers_from_csv(params[:readerlist]))
          render :preview
        else
          render :new, status: (@csv_error ? :unprocessable_entity : :ok)
        end
      end

      private

      def invite
        notice = []
        if (invites = params[:invite_reader])
          count = 0
          Array(invites).each do |id|
            next unless (reader = Reader.find_by(id:))

            reader.groups << @group unless reader.is_in?(@group)
            @group.send_welcome_to(reader)
            count += 1
          end
          notice << "#{count} existing"
        end
        skipped = []
        if (imports = params[:import_reader])
          count = 0
          Array(imports).each do |i|
            reader = Reader.new(params.fetch("reader_#{i}", {}).permit(*FIELDS))
            reader.create_password!
            if reader.save
              reader.groups << @group
              reader.send_group_invitation_message(@group)
              count += 1
            else
              skipped << [reader.email.presence || reader.name, reader.errors.full_messages.to_sentence]
            end
          end
          notice << "#{count} new"
        end
        flash[:notice] = notice.join(" and ") + " readers invited into the #{@group.name} group"
        if skipped.any?
          flash[:error] = "Not invited: " + skipped.map { |who, why| "#{who} (#{why})" }.join("; ")
        end
        redirect_to admin_group_url(@group), status: :see_other
      end

      def readers_from_csv(readerdata)
        CSV.parse(readerdata).map do |line|
          csv = line.collect { |value| value ? value.gsub(/^ */, "").chomp : "" }
          input = {}
          input[:honorific] = csv.shift if Radiant::Config["reader.show_honorifics?"]
          %i[forename surname email phone post_organisation].each { |field| input[field] = csv.shift }
          reader = Reader.find_by(email: input[:email]) || Reader.new(input)
          # Only to validate, and not passed on. Only for somebody new, as
          # it saves a reader who's already here (2 Jan 2027).
          reader.create_password! if reader.new_record?
          reader.valid? # so errors show on the preview
          reader
        end
      rescue CSV::MalformedCSVError => e
        @csv_error = e.message
        nil
      end
    end
  end
end
