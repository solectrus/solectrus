# The electricity price of each quarter hour of the forecast as a low chart
# of bars, below the chart of the PV forecast (#2150). So the cheap hours
# and the sun show one above the other.
# Each bar takes a color from the cheapest to the most expensive quarter
# hour (chartPluginPriceSteps.ts). The axis and the tooltip name the price.
#
# Its time axis and the width of its y-axis are those of the forecast charts,
# so a quarter hour stands below the same one of the charts above.
#
# Only while the electricity price varies over a day: by a dynamic price or
# by price tiers (see #supported?). A day with one fixed price for all of
# its quarter hours stays empty. A quarter hour of a dynamic day without a
# price shows grey, and its tooltip names the reason (see #gap_dataset).
#
# The prices show in the hundredth part of the currency, like 28,94 ct/kWh,
# where the currency has a common symbol for it (Currency.subunit_symbol).
class Sensor::Chart::ElectricityRateForecast < Sensor::Chart::Base
  include Sensor::Chart::Concerns::PricePerKwh

  FORECAST = Sensor::Chart::Concerns::Forecast
  private_constant :FORECAST

  # Today and tomorrow: the spot prices reach no further
  SPOT_DAYS = 2
  private_constant :SPOT_DAYS

  GAP_ID = 'electricity_rate_gap'.freeze
  private_constant :GAP_ID

  PADDING = 8
  # The gap between the chart and the names of the days below, and the room
  # for both
  DAY_NAMES_MARGIN = 16
  PADDING_BOTTOM = 36
  private_constant :PADDING, :DAY_NAMES_MARGIN, :PADDING_BOTTOM

  # Room above and below the prices, without two different prices: the top
  # bar keeps off the edge, and the cheapest bar keeps a height
  GRACE = '10%'.freeze
  private_constant :GRACE

  # Whether the chart shows: while a day of the chart has a price that
  # varies. A dynamic price shows only for today and tomorrow, because the
  # days after have no spot price yet and would be grey. The tiers are known
  # for every day.
  def supported?
    (dynamic_dates.none? || days.count <= SPOT_DAYS) && (dynamic_dates.any? || tiered_dates.any?)
  end

  def type = 'line'

  def chart_sensor_names = %i[electricity_rate]

  def options
    step = FORECAST::SERIES_INTERVAL.in_milliseconds
    super.deep_merge(
      # Room for the label of the top tick, and below for the names of the days
      layout: { autoPadding: false, padding: { top: PADDING, bottom: PADDING_BOTTOM } },
      interaction: { intersect: false, mode: 'index' },
      plugins: {
        priceSteps: { enabled: true, dataset: 'electricity_rate', gapDataset: GAP_ID, step: },
        # The cheapest and the dearest quarter hour, each with its price,
        # without the "/kWh" of the tooltip. The plugin keeps the room for
        # their pills on the axis, in pixels: the height of the chart varies.
        extremes: { dataset: 'electricity_rate', step:, unit: subunit || Currency.symbol, room: true },
        # As in the charts above
        hoverSync: FORECAST::HOVER_SYNC,
        # The names of the days, at the foot of the outlook
        customXAxisLabels: { enabled: true, labels: day_labels, margin: DAY_NAMES_MARGIN },
      },
      # The gaps keep out of the axis of the prices, which would else reach
      # down to their zero
      scales: { GAP_ID => { axis: 'y', display: false } },
    )
  end

  private

  def build_data
    schedule.spot_prices.preload(%i[electricity], dynamic_dates) if dynamic_dates.any?
    labels = quarters.map { timestamp_to_ms(it) }
    # A day with one fixed price stays empty: its price would shift the
    # colors and tell nothing
    varying = (dynamic_dates + tiered_dates).to_set
    rates = quarters.map { in_unit(schedule.price_at(:electricity, it)) if varying.include?(it.to_date) }
    # Without any spot price, the grey chart stays and tells the reason
    gaps = gap_dataset(rates)
    return if rates.none? && gaps.nil?

    rate = build_dataset(:electricity_rate, { data: rates })
    { labels:, datasets: [rate.merge(tooltipRows: tier_rows(rates)).compact, gaps].compact }
  end

  # The names of the tiers of each quarter hour with a price, each in a row
  # of its own below the price in its tooltip: "Price tier: NT",
  # "Grid fee: Low". Nil without a tier on any day.
  def tier_rows(rates)
    rows = quarters.zip(rates).map { |time, rate| tiers_at(time).map { |name, tier| "#{tier_kind(name)}: #{tier}" }.presence if rate }
    rows if rows.any?
  end

  # { name => name of the tier } of the electricity price and the grid fee
  # at a time, without a price that has no tiers on its date
  def tiers_at(time) = %i[electricity grid_fee].index_with { schedule.tier_name_at(it, time) }.compact

  def tier_kind(name) = name == :electricity ? I18n.t('forecast.price_tier') : Price.human_enum_name(:name, name)

  # The quarter hours of the dynamic days without a price, which the chart
  # shades grey, on an axis of their own. Each names its reason as the row of its tooltip: the spot
  # prices of tomorrow come out in the afternoon of today, so a gap
  # tomorrow is one that is not published yet. A gap today is one of the
  # collector. Nil without a gap.
  def gap_dataset(rates)
    reasons = quarters.zip(rates).map { |time, rate| gap_reason(time.to_date) if rate.nil? && dynamic_dates.include?(time.to_date) }
    return if reasons.none?

    {
      id: GAP_ID,
      label: '',
      data: reasons.map { 0 if it },
      yAxisID: GAP_ID,
      tooltipTexts: reasons.map { I18n.t(it, scope: 'forecast.price_gap') if it },
      colorClass: 'bg-price-gap',
      showLine: false,
      fill: false,
      pointRadius: 0,
      pointHoverRadius: 0,
    }
  end

  def gap_reason(date) = date > Date.current ? :pending : :missing

  def schedule = @schedule ||= Price::Schedule.new

  def days = timeframe.beginning.to_date..timeframe.ending.to_date

  # The name of each day at its noon, as below the PV forecast
  def day_labels
    noons = days.index_with { { noon_timestamp: timestamp_to_ms(it.in_time_zone.change(hour: 12)) } }
    Sensor::Forecast::LabelBuilder.new(noons).build_labels
  end

  # The days of the chart with a dynamic price
  def dynamic_dates
    @dynamic_dates ||= days.select { schedule.dynamic?(:electricity, it) }
  end

  # The days of the chart with a fixed price whose tiers, or the tiers of
  # the grid fee, give its quarter hours more than one price
  def tiered_dates
    @tiered_dates ||=
      (days.to_a - dynamic_dates).select do |date|
        schedule.tiered_on?(date) && Price::SpotPrices.quarters_of(date).map { schedule.electricity_amount_at(it) }.uniq.many?
      end
  end

  def quarters
    @quarters ||= Price::SpotPrices.quarters_between(days.first.beginning_of_day, days.last.tomorrow.beginning_of_day)
  end

  # No line and no point: the plugin draws the bars in their colors. The
  # row of the tooltip names the price, as the chart has no title of its own.
  def style_for_sensor(sensor)
    super.merge(showLine: false, fill: false, pointRadius: 0, pointHoverRadius: 0, tooltipPrefix: true)
  end

  def zoom_options = {}

  def crosshair_options = FORECAST::CROSSHAIR

  # The shade of the time after now, as in the charts above
  def now_shade_options = FORECAST::NOW_SHADE

  # The axis of the forecast charts, without ticks and grid
  def x_scale_options
    {
      type: 'time',
      adapters: { date: { zone: Time.zone.name } },
      min: timestamp_to_ms(days.first.beginning_of_day),
      max: timestamp_to_ms(days.last.tomorrow.beginning_of_day),
      offset: false,
      display: false,
      time: FORECAST::TIME_OPTIONS,
    }
  end

  # The width of the y-axis of the charts above, so the time lines up.
  # The axis spans the prices, not from zero: the chart is low, and the
  # cheap hours shall stand out against the dear ones.
  def y_scale_options
    {
      widthGroup: FORECAST::GROUP,
      beginAtZero: false,
      **price_limits(data&.dig(:datasets, 0, :data), top: 0, bottom: 0, grace: GRACE),
      # The axis shows the currency (or its hundredth part) alone, at its
      # top, as the charts above. The chart is too low for a price at a
      # tick, and the pills name the cheapest and the dearest one. The unit
      # of a price per kWh would widen the axes of all charts, the tooltip
      # names it.
      ticks: { callback: 'formatUnitAtTop', topUnit: subunit || Currency.symbol, unitAlone: true },
      grid: { drawTicks: false },
      border: { display: false },
    }
  end
end
