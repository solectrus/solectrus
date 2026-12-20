# The bonus of the supplier for the heat pump (see BonusAmount). It is a part of
# heatpump_costs_grid already.
class Sensor::Definitions::HeatpumpBonus < Sensor::Definitions::FinanceBase
  include Sensor::Definitions::BonusAmount

  value

  depends_on :heatpump_power_grid

  aggregations stored: false, computed: [:sum], meta: [:sum]

  def costs_sensor_name = :heatpump_costs_grid
end
