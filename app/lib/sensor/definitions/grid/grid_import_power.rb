class Sensor::Definitions::GridImportPower < Sensor::Definitions::Base
  value unit: :watt, range: (0..), category: :grid

  color background: 'bg-sensor-grid'

  icon 'bolt'

  aggregations stored: %i[sum max], top10: true

  chart { |timeframe| Sensor::Chart::GridImportPower.new(timeframe:) }

  trend
end
