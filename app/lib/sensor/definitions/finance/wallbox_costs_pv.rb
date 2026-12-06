class Sensor::Definitions::WallboxCostsPv < Sensor::Definitions::FinanceBase
  depends_on :wallbox_power, :wallbox_power_grid

  def required_prices
    [:feed_in]
  end

  def sql_calculation
    # PV power for wallbox consumption = max(wallbox_power - wallbox_power_grid, 0)
    # Similar to house_costs_pv but for wallbox
    feed_in_cost_sql { "#{pv_part_sql(:wallbox_power, :wallbox_power_grid, it)} / 1000.0" }
  end

  def calculate_with_prices(wallbox_power:, wallbox_power_grid:, prices:)
    return unless wallbox_power && wallbox_power_grid

    feed_in_price = prices[:feed_in]
    return unless feed_in_price

    pv_power = [wallbox_power - wallbox_power_grid, 0].max
    pv_power / 1000.0 * feed_in_price
  end
end
