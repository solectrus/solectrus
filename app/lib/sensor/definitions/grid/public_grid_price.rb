# The exchange price of each quarter hour, net per kWh, from the spot market.
# The collector of public data writes it to the
# measurement PublicGrid, which every installation has, like the measurement
# of the power splitter. So the sensor needs no configuration (see
# Sensor::Config). A dynamic price entry with the sensor number 0 reads it and
# takes its factor and its surcharge (see PriceDynamic).
#
# Like Sensor::Definitions::ElectricityPrice, the summaries never store it.
class Sensor::Definitions::PublicGridPrice < Sensor::Definitions::Base
  MEASUREMENT = 'PublicGrid'.freeze
  FIELD = 'price'.freeze
  public_constant :MEASUREMENT, :FIELD

  value unit: :money_per_kwh, category: :grid

  aggregations stored: false
end
