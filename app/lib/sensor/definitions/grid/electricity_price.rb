# The dynamic electricity price of a supplier for each quarter hour, gross per
# kWh (#2150). A collector like tibber-collector writes it for today and
# tomorrow. A dynamic price entry reads one of the numbered sensors (see
# Price::SpotPrices and Sensor::Definitions::PriceSensorNumber).
#
# The summaries never store it, and no finance sensor depends on it: most
# installations have no collector, and their finance sensors would go.
#
# No aggregation: a mean of the rates is not the price paid, which is the
# money over the energy of the finance sensors.
class Sensor::Definitions::ElectricityPrice < Sensor::Definitions::Base
  include Sensor::Definitions::PriceSensorNumber

  value unit: :money_per_kwh, category: :grid

  aggregations stored: false
end
