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

  def initialize(value:, timeframe:, tooltip: false)
    super()
    @value = value
    @timeframe = timeframe
    @tooltip = tooltip
  end

  attr_reader :value, :timeframe, :tooltip

  def render? = !value.nil?

  delegate :now?, to: :timeframe

  def figure
    safe_join([('Ø ' if mean?), render(Sensor::Value::Component.new(value, :electricity_rate, precision: 2))].compact)
  end

  # The price paid of a timeframe is a mean, except with one price for the
  # whole timeframe
  def mean?
    return false if now?

    !Price::Schedule.new.one_electricity_price?(timeframe.effective_dates)
  end

  # A click opens the chart of the price. The live chart takes its point
  # from here, at the current time: the price is the one of now, while the
  # newest reading of a collector can be older. A click with a modifier or
  # with the middle button, which the chart leaves to the browser, must not
  # open the link of the segment instead.
  def link_data
    live = now? ? { stats_with_chart__component_target: 'current', sensor_name: 'electricity_rate', value:, time: Time.current.to_i } : {}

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
end
