# The prices that a price sensor of a dynamic price holds in InfluxDB (see
# PriceDynamic), so the form can tell whether the chosen sensor has prices
# for the period of the entry.
#
# `first` and `last` are the times of the first and of the last price up to
# the end of today, nil for a sensor without prices. An entry can start long
# before the installation, so the search for the first price has no start.
Price::SensorCoverage = Data.define(:first, :last)

# The methods sit in a class body, as in ChargingSession::Sums
class Price::SensorCoverage
  # How long a sensor without prices stays cached, and the shortest time for
  # a last price
  RECHECK = 5.minutes
  private_constant :RECHECK

  # The start of the search for the first and the last price
  SINCE = Time.utc(1970)
  private_constant :SINCE

  # { number => coverage } of the configured sensors of a name
  def self.of(name)
    sensors = Price.price_sensors(name)
    return {} if sensors.empty?

    firsts = cached(:first, sensors.values) { Sensor::Query::FirstSeen.new(it, since: SINCE).call }
    lasts = cached(:last, sensors.values) { Sensor::Query::LastSeen.new(it, since: SINCE).call }
    sensors.transform_values { new(firsts[it], lasts[it]) }
  end

  # { sensor => time } of the sensors, from the cache, and from InfluxDB in
  # one query for the sensors that it lacks. The key holds the field of the
  # sensor, so a change of the configuration reads anew. A first price stays
  # for a day, as only a backfill changes it. A last price stays until the
  # time of its point, because a collector writes the prices of a day ahead
  # and so no new one before. A sensor without prices, or with a last price
  # in the past, checks again after a few minutes.
  def self.cached(kind, sensors)
    keys = sensors.index_with { ['price_sensor_range', kind, it, Sensor::Config.measurement(it), Sensor::Config.field(it)] }
    found = Rails.cache.read_multi(*keys.values)
    missing = sensors.reject { found.key?(keys[it]) }
    read = missing.any? ? yield(missing) : {}

    missing.each do |sensor|
      time = read[sensor]
      expires_in = kind == :first && time ? 1.day : [(time || Time.current) - Time.current, RECHECK].max
      Rails.cache.write(keys[sensor], time, expires_in:)
    end
    sensors.index_with { |sensor| found.fetch(keys[sensor]) { read[sensor] } }
  end
  private_class_method :cached

  # Whether the sensor has a price for the current quarter hour. A price
  # holds for at most an hour, so a sensor without a price in the last hour
  # has no current one.
  def current? = last.present? && last >= Price::SpotPrices::HOLD.ago

  # The data that the form needs to judge a period (see
  # Price::SensorStatus::Component)
  def to_h = { first: first&.to_date&.iso8601, last: last&.to_date&.iso8601, current: current? }
end
