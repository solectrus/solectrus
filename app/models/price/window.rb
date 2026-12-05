# A time window of tier 2 or up of an electricity price: the tier, the
# type of day, the local times of its start and its end, and the months in
# which it applies. Tier 1 has no windows: it is the rest of the day.
#
# A window lies within one calendar day, so a tier from 22:00 to 06:00 is two
# windows: 00:00-06:00 and 22:00-24:00. The times are wall-clock times, and a
# day with a change of the daylight saving time has 23 or 25 hours.
#
# The months are empty when the window applies all year.
Price::Window = Data.define(:tier, :day_type, :from, :to, :months)

# The methods sit in a class body and not in the block of Data.define, like
# ChargingSession::Sums
class Price::Window
  DAY_TYPES = %w[weekday saturday sunday].freeze
  public_constant :DAY_TYPES

  MINUTES_PER_DAY = 24 * 60
  public_constant :MINUTES_PER_DAY

  # The times lie on quarter hours, the cells of the form (see
  # Price::TierSchedule)
  STEP = 15
  public_constant :STEP

  TIME_FORMAT = /\A(?<hour>\d{1,2}):(?<minute>[0-5]\d)\z/
  private_constant :TIME_FORMAT

  # Builds a window from a hash of the form or of the column, with string or
  # symbol keys and the times as "HH:MM"
  def self.from_h(hash)
    hash = hash.to_h.stringify_keys
    new(
      tier: hash['tier'].presence&.to_i,
      day_type: hash['day_type'].presence,
      from: minutes(hash['from']),
      to: minutes(hash['to']),
      months: Array(hash['months']).compact_blank.map(&:to_i).uniq.sort,
    )
  end

  # Minutes after midnight of "HH:MM", nil for anything else
  def self.minutes(text)
    match = TIME_FORMAT.match(text.to_s.strip)
    match && ((match[:hour].to_i * 60) + match[:minute].to_i)
  end
  private_class_method :minutes

  def valid?
    PriceTiers::TIERS.include?(tier) && DAY_TYPES.include?(day_type) && valid_times? && months.all? { it.between?(1, 12) }
  end

  def valid_times?
    return false unless from && to

    from >= 0 && to <= MINUTES_PER_DAY && from < to && (from % STEP).zero? && (to % STEP).zero?
  end

  def applies_in?(month)
    months.empty? || months.include?(month)
  end

  # Whether the two windows can apply at the same time
  def overlaps?(other)
    day_type == other.day_type && (from...to).overlap?(other.from...other.to) &&
      (months.empty? || other.months.empty? || months.intersect?(other.months))
  end

  def from_text = self.class.text(from)

  def to_text = self.class.text(to)

  def self.text(minutes)
    minutes && format('%<hour>02d:%<minute>02d', hour: minutes / 60, minute: minutes % 60)
  end

  def to_h
    { 'tier' => tier, 'day_type' => day_type, 'from' => from_text, 'to' => to_text, 'months' => months }
  end
end
