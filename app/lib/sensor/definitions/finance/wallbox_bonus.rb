# The bonus of the supplier for the cars (see BonusAmount). It is a part of
# wallbox_costs_grid already.
class Sensor::Definitions::WallboxBonus < Sensor::Definitions::FinanceBase
  include Sensor::Definitions::BonusAmount

  value

  depends_on :wallbox_power_grid

  aggregations stored: false, computed: [:sum], meta: [:sum]

  def costs_sensor_name = :wallbox_costs_grid
end
