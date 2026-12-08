# The electricity price per kWh, as Price::Schedule answers it for the grid
# import: the amount of the tier of the price, with the difference of the
# tier of the grid fee, or the rate of a dynamic price.
#
# Hours and a day draw the price of each quarter hour. A price holds for its
# quarter hour, so the line steps. A longer timeframe draws the price paid
# per kWh of each day, month or year as a line: the energy costs of the grid
# import divided by its energy, so a kWh at a cheap hour counts as much as
# one at an expensive hour. A faint band behind it spans the spread of a
# typical day of the period: from the mean of the lowest prices of its days
# up to the mean of their highest prices. So one extreme quarter hour, like a
# negative spot price, does not stretch the band of a whole year. The
# tooltip names the price paid, the band and the extremes of the period.
class Sensor::Chart::ElectricityRate < Sensor::Chart::Base
  # The band, as the one of the PV forecast (Concerns::ForecastBand)
  BAND_STYLE = {
    type: 'line',
    borderWidth: 0,
    pointRadius: 0,
    pointHoverRadius: 0,
    fillOpacity: 0.15,
    fillOpacityBottom: 0.04,
    # The faint fill vanishes on the dark background
    darkFillOpacity: 0.35,
    order: 1,
  }.freeze
  private_constant :BAND_STYLE

  PAID_STYLE = {
    borderWidth: 3,
    pointRadius: 4,
    pointHoverRadius: 6,
    fill: false,
    order: 0,
  }.freeze
  private_constant :PAID_STYLE

  def decimals = Sensor::Units[:money_per_kwh].exact_precision

  private

  def chart_sensor_names = %i[electricity_rate]

  def build_data = timeframe.short? ? quarter_data : range_data

  def schedule = @schedule ||= Price::Schedule.new

  # A point at the start of each quarter hour, and one at the end of the
  # timeframe that holds the last price, so the last step has its width. The
  # live view draws the last hour, which begins within a quarter hour: its
  # first step starts with the hour, not before it.
  def quarter_data
    beginning, ending = series_timeframe.then { [it.beginning, it.ending] }
    quarters = Price::SpotPrices.quarters_between(beginning, ending)
    quarters[0] = beginning if timeframe.now?
    preload_spot_prices(quarters.map(&:to_date).uniq)
    values = quarters.map { rate_at(it) }

    {
      labels: [*quarters, ending].map { timestamp_to_ms(it) },
      datasets: [build_dataset(:electricity_rate, { data: [*values, values.last] })],
    }
  end

  # The band, the extremes and the price paid of each period of the
  # timeframe
  def range_data
    dates = timeframe.effective_dates
    day_ranges = Price::ElectricityRanges.new(schedule).call(dates.to_a)
    periods = dates.group_by { period_of(it) }
    ranges = periods.transform_values { price_range(it.filter_map { day_ranges[it] }) }.compact
    return if ranges.empty?

    daily = periods.values.all?(&:one?)
    paid = ranges.keys.map { paid_prices[it] }
    { labels: ranges.keys.map { timestamp_to_ms(it) }, datasets: range_datasets(*ranges.values.transpose, paid, daily:) }
  end

  # Three rows in the tooltip, from the last dataset to the first: the price
  # paid, the band from its lower end to its upper one, and the extremes of
  # the period below the band. The band shows no row where it has no width,
  # as for a fixed price, and the extremes then follow the price paid. They
  # stay out where they are the ends of the band, like for a period of one
  # day. The extremes take no dataset of their own, so they do not stretch
  # the axis.
  def range_datasets(lows, highs, mins, maxs, paid, daily:)
    sensor = Sensor::Registry[:electricity_rate]
    band_rows, paid_rows = extremes_rows(lows, highs, mins, maxs)
    band_label = I18n.t(daily ? 'data.daily_range' : 'data.average_daily_range')

    [
      line_dataset(sensor, lows, :band_min, fill: false, tooltip: false, **BAND_STYLE),
      line_dataset(sensor, highs, :band_max, label: band_label, fill: 0, tooltipRows: band_rows, tooltipRowsMuted: true, tooltipOpacity: 0.3, **BAND_STYLE),
      line_dataset(sensor, paid, :paid, label: I18n.t('data.price_paid'), tooltipRows: paid_rows, tooltipRowsMuted: true, **PAID_STYLE),
    ]
  end

  # [rows below the band, rows below the price paid] of each period: the
  # extremes below the band, or below the price paid where the band has no
  # width
  def extremes_rows(lows, highs, mins, maxs)
    lows.zip(highs, mins, maxs).map do |low, high, min, max|
      next [nil, nil] if [low, high] == [min, max]

      row = [extremes_row(min, max)]
      low == high ? [nil, row] : [row, nil]
    end.transpose
  end

  # The extremes as the tooltip writes an interval: the unit once
  def extremes_row(min, max)
    lowest, highest = [min, max].map { Sensor::ValueFormatter.new(it, unit: :money_per_kwh).to_s }
    unit = highest[/\s(\D+)\z/, 1]
    lowest = lowest.delete_suffix(unit).rstrip if unit && lowest.end_with?(unit)
    "#{I18n.t('data.extremes')}: #{lowest} – #{highest}"
  end

  def line_dataset(sensor, data, suffix, label: '', **style)
    {
      id: "#{sensor.name}_#{suffix}",
      label:,
      unit: sensor.unit,
      data:,
      type: 'line',
      # Smooth, as the other lines, but never beyond the values of the
      # periods, so the band keeps to the prices of the tariff
      tension: 0.4,
      cubicInterpolationMode: 'monotone',
      colorClass: color_class(sensor),
      noGradient: true,
      **style,
    }
  end

  def period_of(date)
    case sql_grouping_period
    when :year then date.beginning_of_year
    when :month then date.beginning_of_month
    else date
    end
  end

  # [mean of the lowest, mean of the highest, lowest, highest] of the
  # [lowest, highest] prices of days, nil without one
  def price_range(day_ranges)
    return if day_ranges.empty?

    lows, highs = day_ranges.transpose
    [lows.sum / lows.size, highs.sum / highs.size, lows.min, highs.max].map { it.round(decimals) }
  end

  # { period => price paid per kWh } from the daily summaries, nil for a
  # period without grid import
  def paid_prices
    @paid_prices ||= begin
      totals =
        Sensor::Query::Total
          .new(timeframe) do |q|
            q.sum :grid_energy_costs, :sum
            q.sum :grid_import_power, :sum
            q.group_by sql_grouping_period
          end
          .call
      energies = totals.grid_import_power(:sum, :sum) || {}

      (totals.grid_energy_costs(:sum, :sum) || {}).to_h do |period, costs|
        [period.to_date, Sensor::Definitions::ElectricityRate.paid(costs, energies[period])&.round(decimals)]
      end
    end
  end

  # The spot prices of the days of the quarter hours, in one query instead
  # of one per day
  def preload_spot_prices(dates)
    schedule.spot_prices.preload(%i[electricity], dates.select { schedule.dynamic?(:electricity, it) })
  end

  def rate_at(time) = schedule.price_at(:electricity, time)&.round(decimals)

  def style_for_sensor(sensor) = super.merge(stepped: (true if timeframe.short?)).compact
end
