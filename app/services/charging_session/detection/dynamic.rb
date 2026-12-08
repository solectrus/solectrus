# The money of the sessions of a chunk at a dynamic price (see PriceDynamic),
# on the days with one. A session stores it beside its energy per tier, of
# all of its energy and of its grid share: as :sum_dynamic at the electricity
# price, as :sum_feed_in_dynamic at the feed-in price (see
# Sensor::SummaryDynamic::AGGREGATIONS). The unit is kWh times money per
# kWh, so the money is the cost itself (see ChargingSession::Cost).
#
# The money comes from the energy of the session, which the 15-minute means of
# the wallbox spread over its quarter hours (see Price::QuarterMoney), as in
# the build of the summaries. The grid share reads its wider window (see
# ChargingSession::Detection::SPLITTER_CYCLE). One program reads the means of
# the days with a dynamic price and a session.
#
# The means of whole days hold whole quarter hours, also at the edges of a
# session, where the wallbox is idle outside of it. So a session takes the
# quarter hours that it touches whole. A cut by its edges would count the
# idle part twice: once in the mean, once in the overlap.
class ChargingSession::Detection::Dynamic
  # `schedule` is the Price::Schedule, `splitter_window` gives the wider
  # window of the grid share of a session
  def initialize(schedule, splitter_window)
    @schedule = schedule
    @splitter_window = splitter_window
  end

  # Reads the amounts and the means of the days with a dynamic price and a
  # session ({ date => [period, ...] })
  def call(found)
    @plans = schedule.dynamic_plans(found.select { |_, periods| periods.any? }.keys)
    return self if plans.empty?

    schedule.spot_prices.preload(plans.values.flatten.uniq, plans.keys)
    ranges = Sensor::Query::Helpers::Influx::FluxProgram.day_ranges(plans.keys)
    @shapes = Sensor::Query::Helpers::Influx::QuarterShapes.new(%i[wallbox_power wallbox_power_grid], ranges).call
    self
  end

  # { kwh_tiers: { aggregation => money }, kwh_grid_tiers: { ... } } of a
  # session, both empty on a day without a dynamic price. The grid share
  # without energy, or a part without its amounts, has no money.
  def money(date, from, to, kwh, kwh_grid)
    names = plans.fetch(date, [])
    return { kwh_tiers: {}, kwh_grid_tiers: {} } if names.empty?

    {
      kwh_tiers: money_of(kwh, :wallbox_power, [from, to], names),
      kwh_grid_tiers: kwh_grid ? money_of(kwh_grid, :wallbox_power_grid, splitter_window.call(from, to), names) : {},
    }
  end

  private

  attr_reader :schedule, :splitter_window, :plans, :shapes

  def money_of(energy, sensor_name, (from, to), names)
    names.to_h do |name|
      money = shapes.money(sensor_name, energy, *whole_quarters(from, to)) { schedule.spot_prices.billed_at(name, Time.zone.at(it)) }
      [Sensor::SummaryDynamic::AGGREGATIONS[name.to_sym], money&.round(4)]
    end.compact
  end

  # The range from the start of the quarter hour of `from` to the end of
  # the quarter hour of `to`
  def whole_quarters(from, to)
    quarters = Price::SpotPrices.seconds_between(from, to)
    [Time.zone.at(quarters.first), Time.zone.at(quarters.last + Price::SpotPrices::QUARTER.to_i)]
  end
end
