require "cgi/escape"

module RadiantReader
  # A reader's postal address, formatted as the old extension printed it
  # with the snail gem (0.5.7, the version Specialty Timbers runs). The
  # formatting is copied here rather than taken from today's snail, whose
  # 2.x rules differ, so addresses print as they always have.
  #
  # snail is MIT licensed, copyright (c) Lance Ivy: github.com/cainlevy/snail.
  #
  # As before, the country line is left off only for the home country,
  # which the extension never set, so it's snail's default, "USA", unless a
  # site passes another.
  class PostalAddress
    # The countries the profile form offers: snail 0.5.7's USPS list, in its
    # order. The form selects the reader's country, or "USA" if none, as
    # snail's helper did. snail is MIT licensed (see below).
    COUNTRIES = [
      "Afghanistan", "Albania", "Algeria", "Andorra", "Angola", "Anguilla", "Antigua and Barbuda", "Argentina",
      "Armenia", "Aruba", "Ascension", "Australia", "Austria", "Azerbaijan", "Bahamas", "Bahrain",
      "Bangladesh", "Barbados", "Belarus", "Belgium", "Belize", "Benin", "Bermuda", "Bhutan", "Bolivia",
      "Bosnia and Herzegovina", "Botswana", "Brazil", "British Virgin Islands", "Brunei Darussalam",
      "Bulgaria", "Burkina Faso", "Burundi", "Cambodia", "Cameroon", "Canada", "Canary Islands", "Cape Verde",
      "Cayman Islands", "Central African Republic", "Chad", "Channel Islands", "Chile", "China", "Colombia",
      "Comoros", "Costa Rica", "CÔte D'ivoire", "Croatia", "Cuba", "Curacao", "Cyprus", "Czech Republic",
      "Democratic Republic of the Congo", "Denmark", "Djibouti", "Dominica", "Dominican Republic",
      "East Timor", "Ecuador", "Egypt", "El Salvador", "England", "Equatorial Guinea", "Eritrea", "Estonia",
      "Ethiopia", "Falkland Islands", "Faroe Islands", "Fiji", "Finland", "France", "French Guiana",
      "French Polynesia", "Gabon", "Gambia", "Georgia", "Germany", "Ghana", "Gibraltar", "Greece", "Greenland",
      "Grenada", "Guadeloupe", "Guatemala", "Guinea", "Guinea-Bissau", "Guyana", "Haiti", "Honduras",
      "Hong Kong", "Hungary", "Iceland", "India", "Indonesia", "Iran", "Iraq", "Ireland", "Isle of Man",
      "Israel", "Italy", "Jamaica", "Japan", "Jordan", "Kazakhstan", "Kenya", "Kiribati", "Korea", "Kuwait",
      "Kyrgyzstan", "Laos", "Latvia", "Lebanon", "Lesotho", "Liberia", "Libya", "Liechtenstein", "Lithuania",
      "Luxembourg", "Macao", "Macedonia", "Madagascar", "Malawi", "Malaysia", "Maldives", "Mali", "Malta",
      "Martinique", "Mauritania", "Mauritius", "Mayotte", "Mexico", "Moldova", "Monaco", "Mongolia",
      "Montenegro", "Montserrat", "Morocco", "Mozambique", "Myanmar", "Namibia", "Nauru", "Nepal",
      "Netherlands", "Netherlands Antilles", "New Caledonia", "New Zealand", "Nicaragua", "Niger", "Nigeria",
      "North Korea", "Northern Ireland", "Norway", "Oman", "Pakistan", "Palestinian Territory", "Panama",
      "Papua New Guinea", "Paraguay", "Peru", "Philippines", "Pitcairn Island", "Poland", "Portugal", "Qatar",
      "Republic of the Congo", "Reunion", "Romania", "Russia", "Rwanda", "Saint Helena",
      "Saint Kitts and Nevis", "Saint Lucia", "Saint Pierre and Miquelon", "Saint Vincent and the Grenadines",
      "San Marino", "Sao Tome and Principe", "Saudi Arabia", "Scotland", "Senegal", "Serbia", "Seychelles",
      "Sierra Leone", "Singapore", "Slovak Republic", "Slovenia", "Solomon Islands", "Somalia", "South Africa",
      "South Georgia", "Spain", "Sri Lanka", "Sudan", "Suriname", "Swaziland", "Sweden", "Switzerland",
      "Syria", "Taiwan", "Tajikistan", "Tanzania", "Thailand", "Togo", "Tonga", "Trinidad and Tobago",
      "Tristan da Cunha", "Tunisia", "Turkey", "Turkmenistan", "Turks and Caicos Islands", "Tuvalu", "Uganda",
      "Ukraine", "United Arab Emirates", "United Kingdom", "Uruguay", "USA", "Uzbekistan", "Vanuatu",
      "Vatican City", "Venezuela", "Vietnam", "Wales", "Wallis and Futuna Islands", "Western Samoa",
      "Western Sahara", "Yemen", "Zambia", "Zimbabwe"
    ].freeze

    attr_reader :line_1, :line_2, :city, :region, :postal_code, :country, :home_country

    def initialize(line_1: nil, line_2: nil, city: nil, region: nil, postal_code: nil, country: nil, home_country: "USA")
      @line_1, @line_2, @city, @region, @postal_code, @country = line_1, line_2, city, region, postal_code, country
      @home_country = home_country
    end

    def to_s
      [line_1, line_2, city_line, country_line].reject { _1.nil? || _1.empty? }.join("\n")
    end

    # The same, escaped and wrapped in <address>, with a <br /> between lines.
    def to_html = "<address>#{CGI.escapeHTML(to_s).gsub("\n", '<br />')}</address>"

    def to_a = to_s.split("\n")

    def city_line
      case country
      when 'China', 'India'
        "#{city}, #{region}  #{postal_code}"
      when 'Brazil'
        "#{postal_code} #{city}-#{region}"
      when 'Mexico', 'Slovakia'
        "#{postal_code} #{city}, #{region}"
      when 'Italy'
        "#{postal_code} #{city} (#{region})"
      when 'Belarus'
        "#{postal_code} #{city}-(#{region})"
      when 'USA', 'Canada', 'Australia', nil, ""
        "#{city} #{region}  #{postal_code}"
      when 'Israel', 'Denmark', 'Finland', 'France', 'Germany', 'Greece', 'Norway', 'Spain', 'Sweden', 'Turkey', 'Cyprus', 'Portugal', 'Macedonia', 'Bosnia and Herzegovina'
        "#{postal_code} #{city}"
      when 'Kuwait', 'Syria', 'Oman', 'Estonia', 'Luxembourg', 'Belgium', 'Iceland', 'Switzerland', 'Austria', 'Moldova', 'Montenegro', 'Serbia', 'Bulgaria', 'Georgia', 'Poland', 'Armenia', 'Croatia', 'Romania', 'Azerbaijan'
        "#{postal_code} #{city}"
      when 'Netherlands'
        "#{postal_code} #{region} #{city}"
      when 'Ireland'
        "#{city}, #{region}"
      when 'England', 'Scotland', 'Wales', 'United Kingdom', 'Russia', 'Russian Federation', 'Ukraine', 'Jordan', 'Lebanon', 'Iran, Islamic Republic of', 'Iran', 'Saudi Arabia', 'New Zealand'
        "#{city}  #{postal_code}"
      when 'Ecuador'
        "#{postal_code} #{city}"
      when 'Hong Kong', 'Iraq', 'Yemen', 'Qatar', 'Albania'
        "#{city}"
      when 'United Arab Emirates'
        "#{postal_code}\n#{city}"
      when 'Japan'
        "#{city}, #{region}\n#{postal_code}"
      when 'Egypt', 'South Africa', 'Isle of Man', 'Kazakhstan', 'Hungary'
        "#{city}\n#{postal_code}"
      when 'Latvia'
        "#{city}, LV-#{postal_code}"
      when 'Lithuania'
        "LT-#{postal_code} #{city}"
      when 'Slovenia'
        "SI-#{postal_code} #{city}"
      when 'Czech Republic'
        "#{postal_code} #{region}\n#{city}"
      else
        "#{city} #{region}  #{postal_code}"
      end
    end

    def country_line = home_country.to_s.upcase == country.to_s.upcase ? nil : country.to_s.upcase
  end
end
