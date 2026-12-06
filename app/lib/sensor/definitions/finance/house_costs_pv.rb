class Sensor::Definitions::HouseCostsPv < Sensor::Definitions::FinanceBase
  depends_on :house_power, :house_power_grid

  def required_prices
    [:feed_in]
  end

  def sql_calculation
    # PV power for house consumption = max(house_power - house_power_grid, 0)
    feed_in_cost_sql { "#{pv_part_sql(:house_power, :house_power_grid, it)} / 1000.0" }
  end

  def calculate_with_prices(house_power:, house_power_grid:, prices:)
    return unless house_power && house_power_grid

    feed_in_price = prices[:feed_in]
    return unless feed_in_price

    pv_power = [house_power - house_power_grid, 0].max
    pv_power / 1000.0 * feed_in_price
  end
end
