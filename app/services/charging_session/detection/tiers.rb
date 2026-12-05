# The energy of the sessions of a chunk in tier 2 and up of the prices with
# tiers (#6250), the electricity price and the grid fee, on the days with
# tiers. The energy is the integral over the part of a session in a tier,
# the grid share over the part of its wider window (see
# ChargingSession::Detection::SPLITTER_CYCLE). One program for each of the
# two sensors reads the whole chunk, and the two run at the same time. The
# segment around a boundary of a tier inside a session is split at the
# boundary (see Sensor::Query::Helpers::Influx::RangeIntegrals).
class ChargingSession::Detection::Tiers
  SENSORS = %i[wallbox_power wallbox_power_grid].freeze
  private_constant :SENSORS

  # { kwh_tiers: { aggregation => kWh }, kwh_grid_tiers: { aggregation => kWh } }
  # of a session (see Sensor::SummaryTiers::STORED_TIERS), the tiers of each
  # price together within its whole, both empty on a day of one tier.
  # `energy` is the entry of the session in the result of #call.
  def self.kwh(energy, kwh, kwh_grid)
    {
      kwh_tiers: parts(energy, :wallbox_power, kwh),
      kwh_grid_tiers: kwh_grid ? parts(energy, :wallbox_power_grid, kwh_grid) : {},
    }
  end

  # The tiers of a price together never hold more than the whole, so tier 1
  # is never negative. Where they do, for example when the wider window of
  # the grid share holds more than its clamped energy, they shrink by one
  # factor (like Sensor::SummaryTiers).
  def self.parts(energy, sensor_name, whole)
    parts = energy.filter_map { |aggregation, values| [aggregation, [values[sensor_name] / 1000.0, 0].max] if values[sensor_name] }
    by_price = parts.group_by { |aggregation, _| Sensor::SummaryTiers::STORED_TIERS.key(aggregation).first }
    by_price.each_value.reduce({}) { |acc, elem| acc.merge(within(elem.to_h, whole)) }
  end
  private_class_method :parts

  # The tiers of one price, within the whole
  def self.within(parts, whole)
    total = parts.values.sum
    return parts.transform_values { it.round(3) } if total <= whole

    factor = whole.fdiv(total)
    parts.transform_values { (it * factor).floor(3) }
  end
  private_class_method :within

  # `schedule` is the Price::Schedule, `splitter_window` gives the wider
  # window of the grid share of a session
  def initialize(schedule, splitter_window)
    @schedule = schedule
    @splitter_window = splitter_window
  end

  # { [from, to] => { aggregation => { sensor_name => Wh } } } of the periods
  # of each date ({ date => [period, ...] })
  def call(found)
    tiered = found.select { |date, periods| periods.any? && schedule.tiered_on?(date) }
    return {} if tiered.empty?

    names = SENSORS.select { Sensor::Config.configured?(it) }
    result = empty_result(tiered, names)
    futures =
      names.index_with do |name|
        list, windows = ranges(tiered.values.flatten(1), name)
        integrals = Sensor::Query::Helpers::Influx::RangeIntegrals.new([name], list, within: windows)
        Concurrent::Promises.future { integrals.call }
      end
    futures.each do |name, future|
      future.value!.each do |(from, to, aggregation), values|
        (result[[from, to]][aggregation] ||= names.index_with(0.0))[name] = values[name]
      end
    end
    result
  end

  private

  attr_reader :schedule, :splitter_window

  # A session on a day with tiers has no energy in a tier it does not touch
  def empty_result(tiered, names)
    tiered.each_with_object({}) do |(date, periods), result|
      aggregations = PriceTiers::TIERED_NAMES.flat_map do |name|
        schedule.windows_on(name, date).keys.map { Sensor::SummaryTiers::STORED_TIERS[[name.to_sym, it]] }
      end
      periods.each { result[[it.from, it.to]] = aggregations.index_with { names.index_with(0.0) } }
    end
  end

  # { [from, to, aggregation] => [[start, stop], ...] }: the parts of each
  # session in tier 2 and up, with the window of each session
  def ranges(periods, sensor_name)
    periods.each_with_object([{}, []]) do |period, (ranges, windows)|
      start, stop = sensor_name == :wallbox_power_grid ? splitter_window.call(period.from, period.to) : [period.from, period.to]
      schedule.stored_ranges(start, stop).each { |aggregation, list| ranges[[period.from, period.to, aggregation]] = list }
      windows << (start..stop)
    end
  end
end
