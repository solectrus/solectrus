# The electricity price below the grid import in its segment. The live view
# shows the price of now, with the grid fee. It is the live value of the
# chart of the price as well. A timeframe shows the price paid per kWh, the
# mean of its grid import (see Sensor::Definitions::ElectricityRate.paid).
#
# The bar and its tooltip show the same price, so the segment finds it once
# with .value_for and hands it to both.
class GridImport::Rate::Component < ViewComponent::Base
  def self.value_for(data:, timeframe:)
    value = timeframe.now? ? price_now : paid(data)
    value&.round(Sensor::Units[:money_per_kwh].exact_precision)
  end

  # The live view asks on each refresh. The windows and the spot prices
  # change on the quarter hours, so the cache holds the price for its
  # quarter hour. The key changes with every saved or deleted price. A
  # quarter hour without a spot price yet is asked again.
  def self.price_now
    now = Time.current
    key = ['electricity-price-now', Price.all.cache_key_with_version, Price::SpotPrices.quarter_seconds(now)]
    Rails.cache.fetch(key, expires_in: Price::SpotPrices::QUARTER, skip_nil: true) { Price::Schedule.new.price_at(:electricity, now) }
  end
  private_class_method :price_now

  def self.paid(data)
    return unless data.respond_to?(:grid_energy_costs) && data.respond_to?(:grid_import_power)

    Sensor::Definitions::ElectricityRate.paid(data.grid_energy_costs, data.grid_import_power)
  end
  private_class_method :paid

  def initialize(value:, timeframe:, variant: :link)
    super()
    @value = value
    @timeframe = timeframe
    @variant = variant
  end

  attr_reader :value, :timeframe, :variant

  # The bar shows a price that changes within a day alone, a dynamic one or
  # one with tiers. A fixed price tells no more than the tariff, also with a
  # new price in the timeframe, so the tooltip and the sheet show it alone.
  # With a bonus, the price paid differs from the tariff, so the bar shows it.
  # The live view only hides it (#hidden?).
  def render?
    return false if value.nil?

    variant != :link || now? || variable_price? || bonus?
  end

  # The live chart of the price takes its point from the bar (#link_data),
  # so the live view keeps it in the page
  def hidden? = now? && !variable_price?

  delegate :now?, to: :timeframe

  def figure
    safe_join([('Ø ' if mean?), render(price)].compact)
  end

  def price
    subunit = Currency.subunit_symbol
    unit = subunit ? { unit_label: "#{subunit}/kWh" } : {}
    Sensor::Value::Component.new(chart_value, :electricity_rate, precision: 2, **unit)
  end

  # The price in the unit of its chart (Sensor::Chart::Concerns::PricePerKwh):
  # in cents where the currency has a common symbol for them, else in the
  # currency
  def chart_value
    Currency.subunit_symbol ? Currency.to_subunit(value) : value
  end

  # The price paid of a timeframe is a mean, except with one price for the
  # whole timeframe
  def mean? = !now? && !one_price?

  # One electricity price for the whole timeframe, without a bonus of the
  # supplier, which lowers the price paid
  def one_price? = !bonus? && schedule.one_electricity_price?(timeframe.effective_dates)

  # A dynamic price or one with tiers in the timeframe, today in the live
  # view
  def variable_price?
    return @variable_price if defined?(@variable_price)

    @variable_price = schedule.variable_electricity_price?(timeframe.effective_dates)
  end

  # A click opens the chart of the price. The live chart takes its point
  # from here, in its unit, at the current time: the price is the one of
  # now, while the newest reading of a collector can be older. A click with
  # a modifier or with the middle button, which the chart leaves to the
  # browser, must not open the link of the segment instead.
  def link_data
    live = now? ? { stats_with_chart__component_target: 'current', sensor_name: 'electricity_rate', value: chart_value, time: Time.current.to_i } : {}

    {
      href: helpers.balance_home_path(sensor_name: 'electricity_rate', timeframe:),
      action: [
        'click->stats-with-chart--component#loadChart:stop:prevent',
        'auxclick->stats-with-chart--component#openInNewTab',
        'keydown.enter->stats-with-chart--component#loadChart:stop',
      ].join(' '),
      stats_with_chart__component_sensor_name_param: 'electricity_rate',
      stats_with_chart__component_chart_url_param: helpers.balance_charts_path(sensor_name: 'electricity_rate', timeframe:),
      **live,
    }
  end

  private

  # Whether a day of the timeframe has a bonus. The last hours count none.
  def bonus?
    return @bonus if defined?(@bonus)

    @bonus = !timeframe.hours? && Bonus.any_in?(timeframe.effective_dates)
  end

  def schedule = @schedule ||= Price::Schedule.new
end
