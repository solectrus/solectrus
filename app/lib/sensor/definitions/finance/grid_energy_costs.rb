# What the energy drawn from the grid costs: the imported kWh at the rate per
# kWh of the tariff in force.
#
# One of the two halves of grid_costs, next to grid_base_fee. Its own sensor
# rather than an expression buried in that sum, so the breakdown in the tooltip
# reads the very number the sum is made of.
#
# A bonus of the supplier (see Bonus) lowers it, whatever consumer it belongs
# to. So the price paid per kWh falls as well (see
# Sensor::Definitions::ElectricityRate).
class Sensor::Definitions::GridEnergyCosts < Sensor::Definitions::FinanceBase
  value

  # The larger half of grid_costs, so it keeps the color of that sum: a bar
  # split into its two parts still reads as the grid costs it was before.
  color background: 'bg-sensor-costs'

  depends_on :grid_import_power

  aggregations stored: false, computed: [:sum], meta: [:sum]

  def required_prices
    [:electricity]
  end

  def bonus_categories = Bonus::ENERGY_SENSORS.keys

  # The energy at the electricity price, which BonusAmount reads as well
  def energy_costs_sql = electricity_cost_sql { energy_sql(:grid_import_power, it) }

  def sql_calculation
    with_bonus_sql("#{energy_costs_sql} / 1000.0")
  end

  def calculate_with_prices(grid_import_power:, prices:)
    electricity_price = prices[:electricity]
    return unless electricity_price && grid_import_power

    grid_import_power * electricity_price / 1000.0
  end
end
