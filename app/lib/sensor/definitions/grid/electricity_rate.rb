# The electricity price per kWh, as a chart of its own (see
# Sensor::Chart::ElectricityRate). Over a day: a colored bar for each quarter
# hour, with its price on a pill at the cheapest and the dearest one. The live
# view: a colored line in steps. Over a longer timeframe: the price paid per
# kWh of each day, month or year, in a band over a typical day of the
# period.
class Sensor::Definitions::ElectricityRate < Sensor::Definitions::Base
  value unit: :money_per_kwh, category: :grid
  color background: 'bg-sensor-costs'

  depends_on :grid_import_power

  home_pages :balance

  chart { |timeframe| Sensor::Chart::ElectricityRate.new(timeframe:) }

  # The prices come from the tariff, not from a measurement
  chart_only

  # The price paid per kWh: the energy costs of the grid import, in money,
  # divided by its energy in Wh. Nil without grid import.
  def self.paid(costs, energy)
    costs * 1000.0 / energy if costs && energy&.positive?
  end
end
