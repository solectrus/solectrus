# The dynamic feed-in price of each quarter hour, gross per kWh, like the
# market value under direct marketing (#4947). A dynamic price entry reads one
# of the numbered sensors (see Price::SpotPrices). Like
# Sensor::Definitions::ElectricityPrice, the summaries never store it.
#
# No aggregation: a mean of the rates is not the price paid, which is the
# money over the energy of the finance sensors.
class Sensor::Definitions::FeedInPrice < Sensor::Definitions::Base
  include Sensor::Definitions::PriceSensorNumber

  value unit: :money_per_kwh, category: :grid

  aggregations stored: false
end
