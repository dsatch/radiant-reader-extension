module RadiantReader
  module Admin
    # Reader messages in Radiant's admin, from the old Admin::MessagesController:
    # the list, new, edit and delete, and a message's page, where it's
    # previewed and sent. The send rules are RadiantReader::Messages'.
    #
    # Changes Dean decided (19 Dec 2026): sending is a POST from the page's
    # form; the preview shows the email's body (the old template was empty);
    # sent times read 12:05:30. NZFFA's "newsletter readers in selected
    # groups" option, with group 211 in the code, isn't here: another
    # extension adds options with add_delivery_option.
    class MessagesController < ::Admin::ResourceController
      include AdminPages

      model_class Message
      before_action :load_model, only: %i[new create edit update remove destroy show preview deliver]
      before_action :set_function, only: :new
      before_action :get_group, only: :new
      before_action(only: %i[create update]) { model.from_form = true }
      helper_method :delivery_options

      # Delivery options other extensions add, such as the membership
      # manager's "subscribed to newsletter": its name, the translation key
      # of its label, whether a message's page offers it (such as only when
      # a setting is made), and a block given the message and the selected
      # groups, giving the readers to send to. Each is shown with the
      # selected groups, after the reader's own options: before "Selected
      # groups...", or after it with after_selected_groups. none_found: the
      # translation key of a notice for when the option finds no one, in
      # place of "All deliveries failed" (as NZFFA's options said "No
      # readers matched the given targetting rules"); nothing is sent or
      # recorded either way.
      class_attribute :delivery_options, default: {}

      def self.add_delivery_option(name, label:, offered: ->(_message) { true }, after_selected_groups: false, none_found: nil,
                                   &readers)
        self.delivery_options = delivery_options.merge(name.to_s => { label:, offered:, readers:, after_selected_groups:,
                                                                      none_found: })
      end

      # The form's Available Tags list, for Radiant's reference popup.
      def tags
        @email_tags, @page_tags = MessageTagReference.split(::Page.tag_descriptions)
        render layout: false
      end

      # The page to preview and send the message.
      def show = render(:show)

      def destroy
        model.destroy
        flash[:notice] = "The message has been succesfully deleted."
        redirect_to admin_messages_url, status: :see_other
      end

      # The email as a reader would get it, shown in the page's frame.
      def preview
        @email = model.preview
        render layout: false
      end

      def deliver
        @groups = selected_groups
        readers = readers_for(params[:delivery])
        return redirect_to(admin_message_url(model), status: :see_other) unless readers

        readers = readers.to_a
        if readers.empty? && (none_found = delivery_options[params[:delivery].to_s]&.dig(:none_found))
          flash[:notice] = t(none_found)
          return redirect_to(admin_message_url(model), status: :see_other)
        end

        failures = model.deliver(readers)
        outcome = Messages.outcome(failures: failures.size, readers: readers.size,
                                   selected_group_ids: @groups.map(&:id))
        case outcome[:notice]
        when :all_failed then flash[:error] = t("reader_extension.all_deliveries_failed")
        when :some_failed then flash[:notice] = t("reader_extension.some_deliveries_failed")
        else flash[:notice] = t("reader_extension.message_delivered")
        end
        unless outcome[:notice] == :all_failed
          model.update!(sent_at: Time.current)
          model.reader_message_deliveries.create!(target_group_ids: outcome[:target_group_ids])
        end
        redirect_to admin_message_url(model), status: :see_other
      end

      private

      def readers_for(option)
        case option
        when "all" then model.possible_readers
        when "inactive" then model.inactive_readers
        when "unsent" then model.undelivered_readers
        when "selected_groups" then @groups.empty? ? [] : Reader.in_any_group(@groups)
        else delivery_options[option.to_s]&.dig(:readers)&.call(model, @groups)
        end
      end

      def selected_groups = params[:group_ids].present? ? Group.find(Array(params[:group_ids]).compact_blank) : []

      # After saving, the message's page, unless continuing to edit.
      def continue_url(options)
        options[:redirect_to] || (params[:continue] ? { action: "edit", id: model.id } : admin_message_url(model))
      end

      def set_function
        model.function_id = params[:function] if params[:function]
      end

      def get_group
        @group = Group.find(params[:group_id]) if params[:group_id]
      end
    end
  end
end
