module RadiantReader
  # Raised by the reader's pages and the pages of extensions that use it,
  # and turned into the sign-in page, the activation page or the access
  # denied page (RadiantReader::ControllerExtensions). From the old
  # reader_extension.rb.
  module ReaderError
    class LoginRequired < StandardError
      def initialize(message = "Login Required") = super
    end

    class ActivationRequired < StandardError
      def initialize(message = "Activation Required") = super
    end

    class AccessDenied < StandardError
      def initialize(message = "Access Denied") = super
    end
  end
end
