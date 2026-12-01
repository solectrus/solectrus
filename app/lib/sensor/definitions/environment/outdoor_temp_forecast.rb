class Sensor::Definitions::OutdoorTempForecast < Sensor::Definitions::Base
  value unit: :celsius, category: :forecast

  color background: gradient(
          stops: {
            -15 => 'bg-sensor-temp-frost',
            5 => 'bg-sensor-temp-cold',
            18 => 'bg-sensor-temp-mild',
            32 => 'bg-sensor-temp-hot',
            40 => 'bg-sensor-temp-scorching',
          },
        )

  chart { |timeframe| Sensor::Chart::OutdoorTempForecast.new(timeframe:) }
end
