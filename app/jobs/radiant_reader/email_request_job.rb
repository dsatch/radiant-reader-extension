module RadiantReader
  # Answers an EmailRequest, after the page has: the reader is looked for,
  # and emailed if there is one. A reader who hasn't confirmed their address
  # and asks for a new password gets the activation message, as before; a
  # code confirms the address itself.
  class EmailRequestJob < ActiveJob::Base
    self.log_arguments = false # the email address

    def perform(request_id, email)
      request = EmailRequest.find_by(id: request_id) or return
      reader = EmailRequest.reader_for(email) or return

      if request.purpose == EmailRequest::SIGN_IN_CODE
        ReaderNotifier.sign_in_code(reader, request.code_for(reader)).deliver_now
      elsif reader.activated?
        reader.send_password_reset_message
      else
        reader.send_activation_message
      end
    end
  end
end
