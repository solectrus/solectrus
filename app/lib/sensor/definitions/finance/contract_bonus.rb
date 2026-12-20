# The bonus of the supplier for the contract (see Bonus), spread over the days
# of its period, as a positive value. It is a part of grid_base_fee already, and
# the tooltips of the costs show it as a row of its own, next to the base fee of
# the tariff.
#
# It needs no #calculate_with_prices: the InfluxDB paths read the amount from
# BaseFee (see Sensor::Query::Helpers::Influx::FinanceCalculation).
class Sensor::Definitions::ContractBonus < Sensor::Definitions::FinanceBase
  # The amount of one day in the daily CTE, which has the column while there is
  # such a bonus (see Sensor::Query::Helpers::Sql::PriceColumns)
  COLUMN = 'contract_bonus_per_day'.freeze
  public_constant :COLUMN

  value

  # Reported where the base fee is
  depends_on :grid_import_power

  aggregations stored: false, computed: [:sum], meta: [:sum]

  def required_prices
    [:electricity]
  end

  # The bonus does not grow with the energy
  def electricity_sensors = []

  def sql_calculation
    Bonus.contract_in_use? ? coalesce(COLUMN) : '0'
  end
end
