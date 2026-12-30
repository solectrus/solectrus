# The flat reduction of the grid fee (section 14a EnWG, module 1, see Price),
# spread over the days, as a positive value. It is a part of grid_base_fee
# already, and the tooltips of the costs show it as a row of its own, next to the
# base fee of the tariff.
#
# It needs no #calculate_with_prices: the InfluxDB paths read the amount from
# BaseFee, like the one of ContractBonus.
class Sensor::Definitions::GridFeeReduction < Sensor::Definitions::FinanceBase
  # The amount of one day in the daily CTE, which has the column while there is
  # a reduction (see Sensor::Query::Helpers::Sql::PriceColumns)
  COLUMN = 'grid_fee_reduction_per_day'.freeze
  public_constant :COLUMN

  value

  # Reported where the base fee is
  depends_on :grid_import_power

  aggregations stored: false, computed: [:sum], meta: [:sum]

  def required_prices
    [:electricity]
  end

  # The reduction does not grow with the energy
  def electricity_sensors = []

  def sql_calculation
    Price.reduction_in_use? ? coalesce(COLUMN) : '0'
  end
end
