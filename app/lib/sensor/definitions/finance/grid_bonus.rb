# The bonuses of the supplier for all consumers (see BonusAmount). They are a
# part of grid_energy_costs already, and the tooltips of the grid costs show
# them as a row of their own.
class Sensor::Definitions::GridBonus < Sensor::Definitions::FinanceBase
  include Sensor::Definitions::BonusAmount

  value

  depends_on :grid_import_power

  aggregations stored: false, computed: [:sum], meta: [:sum]

  def costs_sensor_name = :grid_energy_costs
end
