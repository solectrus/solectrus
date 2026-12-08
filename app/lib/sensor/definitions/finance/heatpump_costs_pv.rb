class Sensor::Definitions::HeatpumpCostsPv < Sensor::Definitions::FinanceBase
  depends_on :heatpump_power, :heatpump_power_grid

  def required_prices
    [:feed_in]
  end

  def sql_calculation
    feed_in_cost_sql { "#{pv_part_sql(:heatpump_power, :heatpump_power_grid, it)} / 1000.0" }
  end

  def calculate_with_prices(heatpump_power:, heatpump_power_grid:, prices:)
    return unless heatpump_power && heatpump_power_grid

    feed_in_price = prices[:feed_in]
    return unless feed_in_price

    pv_power = [heatpump_power - heatpump_power_grid, 0].max
    pv_power / 1000.0 * feed_in_price
  end
end
