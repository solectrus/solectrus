class Sensor::Definitions::GridRevenue < Sensor::Definitions::FinanceBase
  value

  color background: 'bg-sensor-revenue'

  depends_on :grid_export_power
  trend more_is_better: true

  home_pages :balance

  chart { |timeframe| Sensor::Chart::GridRevenue.new(timeframe:) }
  aggregations stored: false, computed: [:sum], top10: true

  def required_prices
    [:feed_in]
  end

  def sql_calculation
    "#{feed_in_cost_sql { energy_sql(:grid_export_power, it) }} / 1000.0"
  end

  def calculate_with_prices(grid_export_power:, prices:)
    return unless grid_export_power

    feed_in_price = prices[:feed_in]
    return unless feed_in_price

    (grid_export_power || 0) * feed_in_price / 1000.0
  end
end
