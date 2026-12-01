class Sensor::Definitions::OutdoorTemp < Sensor::Definitions::Base
  value unit: :celsius, category: :heatpump, nameable: true

  color background: gradient(
          stops: {
            -15 => 'bg-sensor-temp-frost',
            5 => 'bg-sensor-temp-cold',
            18 => 'bg-sensor-temp-mild',
            32 => 'bg-sensor-temp-hot',
            40 => 'bg-sensor-temp-scorching',
          },
        )

  aggregations stored: %i[avg min max], top10: true

  # The weather is neither better nor worse. For the heat pump, each day
  # counts by the heat it made: a hot summer says nothing about the
  # heating.
  trend aggregation: :avg, neutral: true, weight: :heatpump_heating_power

  home_pages :heatpump

  chart { |timeframe| Sensor::Chart::OutdoorTemp.new(timeframe:) }
end
