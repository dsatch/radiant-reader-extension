module RadiantReader
  # The old MessagesController: the messages sent to the signed-in reader,
  # each shown as the email it was, in a frame.
  class MessagesController < ApplicationController
    before_action :require_reader
    before_action :get_messages, only: %i[index]
    before_action :get_message, only: %i[show preview]

    def index
      render
    end

    def show
      render
    end

    # The email the frame on the show page loads, in the message's own
    # layout, so without the site's.
    def preview
      render layout: false
    end

    protected

    def get_messages
      @messages = current_reader.messages
    end

    def get_message
      @message = current_reader.messages.find(params[:id])
      @delivery = @message.delivery_to(current_reader)
    end
  end
end
