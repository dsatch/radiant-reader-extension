# Rails 2.3.18's mail_to, copied from actionpack 2.3.18
# (lib/action_view/helpers/url_helper.rb, MIT licensed, see MIT-LICENSE
# here), with the parts of its tag helper it calls (tag_helper.rb) and
# Rails 2.3's html_escape, so the ported hex mail_to can be checked against
# the original. Unchanged apart from leaving out html_safe, which plain
# strings don't have, and the content_tag block form, which mail_to
# doesn't use.
require "cgi"
require "set"

module OldMailTo
  HTML_ESCAPE = { "&" => "&amp;", ">" => "&gt;", "<" => "&lt;", '"' => "&quot;" }.freeze

  # Rails 2.3's ERB::Util#html_escape (activesupport 2.3.18).
  def html_escape(s) = s.to_s.gsub(/[&"><]/) { |special| HTML_ESCAPE[special] }

  BOOLEAN_ATTRIBUTES = %w(disabled readonly multiple checked).to_set
  BOOLEAN_ATTRIBUTES.merge(BOOLEAN_ATTRIBUTES.map(&:to_sym))

  def mail_to(email_address, name = nil, html_options = {})
    html_options = html_options.stringify_keys
    encode = html_options.delete("encode").to_s
    cc, bcc, subject, body = html_options.delete("cc"), html_options.delete("bcc"), html_options.delete("subject"), html_options.delete("body")

    string = ''
    extras = ''
    extras << "cc=#{CGI.escape(cc).gsub("+", "%20")}&" unless cc.nil?
    extras << "bcc=#{CGI.escape(bcc).gsub("+", "%20")}&" unless bcc.nil?
    extras << "body=#{CGI.escape(body).gsub("+", "%20")}&" unless body.nil?
    extras << "subject=#{CGI.escape(subject).gsub("+", "%20")}&" unless subject.nil?
    extras = "?" << extras.gsub!(/&?$/,"") unless extras.empty?

    email_address_obfuscated = html_escape(email_address)
    email_address_obfuscated.gsub!(/@/, html_options.delete("replace_at")) if html_options.has_key?("replace_at")
    email_address_obfuscated.gsub!(/\./, html_options.delete("replace_dot")) if html_options.has_key?("replace_dot")

    if encode == "javascript"
      html = content_tag("a", name || email_address_obfuscated, html_options.merge({ "href" => "mailto:"+html_escape(email_address)+extras }))
      "document.write('#{escape_javascript(html)}');".each_byte do |c|
        string << sprintf("%%%x", c)
      end
      "<script type=\"#{Mime::JS}\">eval(decodeURIComponent('#{string}'))</script>"
    elsif encode == "hex"
      email_address_encoded = ''
      email_address_obfuscated.each_byte do |c|
        email_address_encoded << sprintf("&#%d;", c)
      end

      protocol = 'mailto:'
      protocol.each_byte { |c| string << sprintf("&#%d;", c) }

      email_address.each_byte do |c|
        char = c.chr
        string << (char =~ /\w/ ? sprintf("%%%x", c) : char)
      end
      content_tag "a", name || email_address_encoded, html_options.merge({ "href" => "#{string}#{extras}" })
    else
      content_tag "a", name || email_address_obfuscated, html_options.merge({ "href" => "mailto:#{email_address}#{extras}" })
    end
  end

  def content_tag(name, content_or_options_with_block = nil, options = nil, escape = true)
    content_tag_string(name, content_or_options_with_block, options, escape)
  end

  def escape_once(html)
    html.to_s.gsub(/[\"><]|&(?!([a-zA-Z]+|(#\d+));)/) { |special| HTML_ESCAPE[special] }
  end

    def content_tag_string(name, content, options, escape = true)
      tag_options = tag_options(options, escape) if options
      "<#{name}#{tag_options}>#{content}</#{name}>"
    end
  
    def tag_options(options, escape = true)
      unless options.blank?
        attrs = []
        if escape
          options.each_pair do |key, value|
            if BOOLEAN_ATTRIBUTES.include?(key)
              attrs << %(#{key}="#{key}") if value
            else
              attrs << %(#{key}="#{escape_once(value)}") if !value.nil?
            end
          end
        else
          attrs = options.map { |key, value| %(#{key}="#{value}") }
        end
        " #{attrs.sort * ' '}" unless attrs.empty?
      end
  end
end
