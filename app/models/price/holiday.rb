# The holidays of an electricity price with tiers (#6250). A holiday has the
# tier windows of a Sunday (see Price::Schedule). Each price keeps its own
# list, because each grid operator counts its own days.
#
# A holiday is a rule that holds for every year: a fixed day as "MM-DD", a day
# relative to Easter Sunday as "easter+1", or "repentance" for the Day of
# Repentance and Prayer, the Wednesday before November 23.
module Price::Holiday
  DATA = YAML.load_file(Rails.root.join('config', 'holidays.yml')).freeze
  private_constant :DATA

  # The known holidays of Germany, Austria and Switzerland in the order of the
  # year, with the name of their text (see Price::Tiers::Component)
  KNOWN = DATA['known'].freeze
  public_constant :KNOWN

  # The rules of the known holidays in the order of the year
  RULES = KNOWN.values.freeze
  public_constant :RULES

  # The known holidays that the form offers: the ones of the country of the
  # installation (COUNTRY), or all of them for another or no country
  def self.offered(country = Rails.configuration.x.country)
    names = DATA.dig('countries', country, 'offered')
    names ? KNOWN.slice(*names) : KNOWN
  end

  # The choice of a new price: the nationwide holidays of the country, or of
  # Germany for another or no country
  def self.default(country = Rails.configuration.x.country)
    KNOWN.values_at(*DATA.dig('countries', country, 'default') || DATA.dig('countries', 'DE', 'default'))
  end

  EASTER = /\Aeaster([+-]\d{1,3})?\z/
  FIXED = /\A(\d\d)-(\d\d)\z/
  private_constant :EASTER, :FIXED

  # The days around Easter that stay in its year: Easter Sunday falls between
  # March 22 and April 25, so January 1 and December 31 are the limits
  EASTER_OFFSETS = (-80..250)
  private_constant :EASTER_OFFSETS

  # A leap year, in which each fixed rule has its day
  LEAP_YEAR = 2024
  private_constant :LEAP_YEAR

  def self.valid?(rule) = relative?(rule) || !fixed(rule, LEAP_YEAR).nil?

  # A rule of a movable day: relative to Easter, or the Day of Repentance
  def self.relative?(rule) = rule == 'repentance' || easter?(rule)
  private_class_method :relative?

  # A rule relative to Easter whose day stays in the year of its Easter
  def self.easter?(rule)
    match = rule.to_s.match(EASTER)
    match.present? && EASTER_OFFSETS.cover?(match[1].to_i)
  end
  private_class_method :easter?

  # The date of a rule in a year, nil for February 29 in a common year
  def self.date(rule, year)
    return Date.new(year, 11, 22).then { it - ((it.wday - 3) % 7) } if rule == 'repentance'

    offset = rule.to_s[EASTER, 1]
    return easter(year) + offset.to_i if offset || rule == 'easter'

    fixed(rule, year)
  end

  def self.fixed(rule, year)
    month, day = rule.to_s.match(FIXED)&.captures&.map(&:to_i)
    Date.new(year, month, day) if month && Date.valid_date?(year, month, day)
  end
  private_class_method :fixed

  # The dates of the rules from the first to the last day of a range
  def self.dates(rules, range)
    (range.begin.year..range.end.year).flat_map { |year| rules.filter_map { date(it, year) } }.select { range.cover?(it) }
  end

  # "MM-DD" of a day as the admin writes it, like "24.12." or "24.12", nil
  # for anything else. A rule relative to Easter stays as it is (see .text).
  def self.parse(text)
    text = text.to_s.strip
    return text if relative?(text)

    day, month = text.match(/\A(\d{1,2})\.(\d{1,2})\.?\z/)&.captures&.map(&:to_i)
    format('%<month>02d-%<day>02d', month:, day:) if day && Date.valid_date?(LEAP_YEAR, month, day)
  end

  # "24.12." of a fixed rule, any other rule as it is
  def self.text(rule)
    month, day = rule.to_s.match(FIXED)&.captures
    month ? "#{day}.#{month}." : rule.to_s
  end

  # Easter Sunday of the Gregorian calendar (the anonymous algorithm of
  # Meeus, Jones and Butcher)
  def self.easter(year) # rubocop:disable Metrics/AbcSize
    a = year % 19
    b, c = year.divmod(100)
    h = ((a * 19) + b - (b / 4) - ((b - ((b + 8) / 25) + 1) / 3) + 15) % 30
    l = (((b % 4) * 2) + 32 + ((c / 4) * 2) - h - (c % 4)) % 7
    m = (a + (h * 11) + (l * 22)) / 451
    month, day = (h + l - (m * 7) + 114).divmod(31)
    Date.new(year, month, day + 1)
  end
end
