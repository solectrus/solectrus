# The electricity price per kWh, as Price::Schedule answers it for the grid
# import: the amount of the tier of the price, with the difference of the
# tier of the grid fee, or the rate of a dynamic price.
#
# Hours and a day draw the price of each quarter hour as a bar, as the
# outlook does (chartPluginPriceSteps.ts): from green for the cheapest
# quarter hour to red for the most expensive one, and both show their price
# on a pill (chartPluginExtremes.ts). The live view draws its few quarter
# hours of the last hour as a line that steps, in the same colors: a price
# holds for its quarter hour, and the price of now joins it on each refresh.
# Their axis spans the prices, not from zero. A longer timeframe draws the
# price paid
# per kWh of each day, month or year as a line: the energy costs of the grid
# import divided by its energy, so a kWh at a cheap hour counts as much as
# one at an expensive hour. A faint band behind it spans the spread of a
# typical day of the period: from the mean of the lowest prices of its days
# up to the mean of their highest prices. So one extreme quarter hour, like a
# negative spot price, does not stretch the band of a whole year. The
# tooltip names the price paid, the band and the extremes of the period.
# The prices are in cents (Concerns::PricePerKwh).
class Sensor::Chart::ElectricityRate < Sensor::Chart::Base
  include Sensor::Chart::Concerns::PricePerKwh

  # The band, as the one of the PV forecast (Concerns::ForecastBand)
  BAND_STYLE = { **BAND_FILL_STYLE, type: 'line', pointRadius: 0 }.freeze
  private_constant :BAND_STYLE

  # Room above the dearest and below the cheapest price of the quarter
  # hours, as shares of the span of the prices: below for the label of the
  # cheapest one
  TOP_ROOM = 0.1
  BOTTOM_ROOM = 0.15
  private_constant :TOP_ROOM, :BOTTOM_ROOM

  # From the cheapest to the most expensive price, as the bars
  PRICE_COLORS = %w[bg-signal-positive-mark bg-signal-warning-mark bg-signal-negative-mark].freeze
  private_constant :PRICE_COLORS

  PAID_STYLE = {
    borderWidth: 3,
    pointRadius: 4,
    pointHoverRadius: 6,
    fill: false,
    order: 0,
  }.freeze
  private_constant :PAID_STYLE

  # The tooltip names the quarter hour below the pointer, in its middle
  # (chartPluginPriceSteps.ts). A longer timeframe names the period below
  # the pointer, as the crosshair marks it, not only on a point. A click
  # opens a period only on its point, not in the empty space between.
  def options
    return super.deep_merge(plugins: { tooltip: { intersect: false } }) unless timeframe.short?

    step = Price::SpotPrices::QUARTER.in_milliseconds
    plugins =
      if bars?
        {
          priceSteps: { enabled: true, dataset: 'electricity_rate', step:, range: (color_range if price_scale) }.compact,
          # Without the "/kWh" of the tooltip
          extremes: { dataset: 'electricity_rate', step:, unit: subunit || Currency.symbol },
        }
      else
        { stepTooltip: { step: } }
      end
    super.deep_merge(plugins:)
  end

  private

  def chart_sensor_names = %i[electricity_rate]

  # The crosshair of the short timeframes, for each timeframe
  def crosshair_options = CROSSHAIR

  # The quarter hours of hours and a day as bars, not of the live view
  def bars? = timeframe.short? && !timeframe.now?

  def y_scale_options
    return super unless timeframe.short?

    limits = price_limits(data&.dig(:datasets, 0, :data), top: TOP_ROOM, bottom: BOTTOM_ROOM)
    # The live view adds the price of each new quarter hour without a
    # reload, so its axis must still grow beyond the prices of the last hour
    limits = limits.transform_keys(min: :suggestedMin, max: :suggestedMax) if timeframe.now?

    super.deep_merge(
      suggestedMin: nil,
      beginAtZero: false,
      **limits,
      # Ticks only at round prices, not at the ends of the axis
      ticks: { beginAtZero: false, includeBounds: false },
    ).compact
  end

  def build_data = timeframe.short? ? quarter_data : range_data

  def schedule = @schedule ||= Price::Schedule.new

  # A point at the start of each quarter hour, whose bar spans the quarter
  # hour. The line of the live view adds one at the end of the timeframe
  # that holds the last price, so the last step has its width. It draws the
  # last hour, which begins within a quarter hour: its first step starts
  # with the hour, not before it.
  def quarter_data
    beginning, ending = series_timeframe.then { [it.beginning, it.ending] }
    quarters = Price::SpotPrices.quarters_between(beginning, ending)
    quarters[0] = beginning if timeframe.now?
    preload_spot_prices(quarters.map(&:to_date).uniq)
    values = quarters.map { rate_at(it) }
    return { labels: quarters.map { timestamp_to_ms(it) }, datasets: [build_dataset(:electricity_rate, { data: values })] } if bars?

    {
      labels: [*quarters, ending].map { timestamp_to_ms(it) },
      datasets: [build_dataset(:electricity_rate, { data: [*values, values.last] }).merge(colorScale: price_scale).compact],
    }
  end

  # The colors of the bars along the prices of a line, from the cheapest to
  # the most expensive price, of its days by default. Nil without two
  # different prices.
  def price_scale(low = color_range.first, high = color_range.last)
    return unless low && high && low < high

    [low, (low + high) / 2.0, high].zip(PRICE_COLORS).map { |value, color_class| { value:, colorClass: color_class } }
  end

  # [cheapest, most expensive] price of the whole days of the timeframe,
  # which the colors span: the last hour or a few hours alone would color
  # a price red that is cheap for its day
  def color_range
    @color_range ||= begin
      beginning, ending = series_timeframe.then { [it.beginning, it.ending - 1.second] }
      dates = (beginning.to_date..ending.to_date).to_a
      preload_spot_prices(dates)
      dates.flat_map { Price::SpotPrices.quarters_of(it) }.filter_map { rate_at(it) }.minmax
    end
  end

  # The band, the extremes and the price paid of each period of the
  # timeframe
  def range_data
    dates = timeframe.effective_dates
    day_ranges = Price::ElectricityRanges.new(schedule).call(dates.to_a)
    periods = dates.group_by { period_start(it) }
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

    # The colors of the quarter hours, from the bottom of the band to its
    # top, so a cheap period shows green as a cheap quarter hour does
    scale = price_scale(lows.compact.min, highs.compact.max)

    [
      line_dataset(sensor, lows, :band_min, fill: false, tooltip: false, **BAND_STYLE),
      line_dataset(sensor, highs, :band_max, label: band_label, fill: 0, tooltipRows: band_rows, tooltipRowsMuted: true, tooltipOpacity: 0.3, colorScale: scale, **BAND_STYLE),
      line_dataset(sensor, paid, :paid, label: I18n.t('data.price_paid'), tooltipRows: paid_rows, tooltipRowsMuted: true, colorScale: scale, **PAID_STYLE),
    ].map(&:compact)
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
    lowest, highest = [min, max].map { ActiveSupport::NumberHelper.number_to_rounded(it, precision: decimals) }
    "#{I18n.t('data.extremes')}: #{lowest} – #{highest} #{unit}"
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

  # [mean of the lowest, mean of the highest, lowest, highest] of the
  # [lowest, highest] prices of days, nil without one
  def price_range(day_ranges)
    return if day_ranges.empty?

    lows, highs = day_ranges.transpose
    [lows.sum / lows.size, highs.sum / highs.size, lows.min, highs.max].map { in_unit(it) }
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
        [period.to_date, in_unit(Sensor::Definitions::ElectricityRate.paid(costs, energies[period]))]
      end
    end
  end

  # The spot prices of the days of the quarter hours, in one query instead
  # of one per day
  def preload_spot_prices(dates)
    schedule.spot_prices.preload(%i[electricity], dates)
  end

  def rate_at(time) = in_unit(schedule.price_at(:electricity, time))

  # No line and no point for the bars: the plugin draws them in their colors
  def style_for_sensor(sensor)
    return super.merge(showLine: false, fill: false, pointRadius: 0, pointHoverRadius: 0) if bars?

    return super unless timeframe.now?

    # The point of a step stands at its start, not where the tooltip does
    super.merge(stepped: true, pointHoverRadius: 0)
  end
end
