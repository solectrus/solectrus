class Sensor::Definitions::InverterPowerForecast < Sensor::Definitions::Base
  value unit: :watt, range: (0..), category: :forecast

  color background: 'bg-sensor-pv'

  aggregations stored: [:sum]

  chart { |timeframe| Sensor::Chart::InverterPowerForecast.new(timeframe:) }
end
