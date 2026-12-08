# { date => [lowest, highest] } of the electricity prices per kWh of dates,
# with the grid fee (see Price::Schedule#electricity_amount_at), without a
# date that has no price. A long timeframe asks for them, like the band of
# the chart of the electricity price.
#
# A dynamic date reads no amount of each quarter hour: InfluxDB gives the
# extremes of the spot prices in each window of the day (see
# Price::SpotPrices#extremes). Within a window the grid fee has one amount,
# and the rate rises with the spot price. So the extremes of the spot prices
# in the windows of a tier of the grid fee give those of the rates.
#
# The extremes see only the points in a window, not a price that holds into
# it from before. A window that starts on a full hour starts with a point of
# a collector of quarter hours or of hours. A date whose windows of the grid
# fee start or end within an hour reads the amount of each quarter hour
# instead, as a date with a fixed price does.
class Price::ElectricityRanges
  DAY = 1440
  private_constant :DAY

  HOUR = 60
  private_constant :HOUR

  def initialize(schedule)
    @schedule = schedule
  end

  def call(dates)
    dynamic, fixed = dates.partition { schedule.dynamic?(:electricity, it) }
    hourly, quarterly = dynamic.partition { hourly_windows?(it) }
    extremes = schedule.spot_prices.extremes(:electricity, window_minutes(hourly))
    schedule.spot_prices.preload(%i[electricity], quarterly) if quarterly.any?
    ranges = (fixed + quarterly).index_with { amounts(it).minmax }
    hourly.each { |date| ranges[date] = dynamic_range(date, extremes.fetch(date, [])) }
    ranges.reject { |_, (lowest, _)| lowest.nil? }
  end

  private

  attr_reader :schedule

  # The prices per kWh of a day: one amount for a fixed price without
  # windows, else the amount of each quarter hour
  def amounts(date)
    return [schedule.electricity_amount_at(date.in_time_zone)].compact unless schedule.dynamic?(:electricity, date) || schedule.tiered_on?(date)

    Price::SpotPrices.quarters_of(date).filter_map { schedule.electricity_amount_at(it) }
  end

  # [lowest, highest] rate of a dynamic date, from the extremes of the spot
  # prices in its windows ([[minute, lowest, highest], ...]). The windows of
  # one tier of the grid fee share their grid fee, so their extremes give
  # two rates, priced at the first window of the tier.
  def dynamic_range(date, windows)
    tiers = windows.group_by { |minute, *| schedule.tier_in(:grid_fee, date, minute) }
    tiers.values.flat_map do |list|
      [list.map { it[1] }.min, list.map { it[2] }.max].map { schedule.electricity_rate_in(date, list.first.first, it) }
    end.minmax
  end

  # Whether the windows of the grid fee on a date start and end on full
  # hours, so that each window of the extremes does as well
  def hourly_windows?(date)
    schedule.windows_on(:grid_fee, date).values.flatten.all? { (it % HOUR).zero? }
  end

  # { date => minutes } of the windows of the extremes of dynamic dates: the
  # longest length that splits the day and the windows of the grid fee into
  # whole windows. All dates take one length, so they read as one run rather
  # than one for each week. A day with a change of the daylight saving time
  # takes a length that splits the change as well.
  def window_minutes(dates)
    length = dates.flat_map { schedule.windows_on(:grid_fee, it).values.flatten }.reduce(DAY, :gcd)
    dates.index_with do |date|
      offsets = [date.in_time_zone, date.next_day.in_time_zone].map { it.utc_offset / 60 }
      offsets.uniq.one? ? length : offsets.reduce(length, :gcd)
    end
  end
end
