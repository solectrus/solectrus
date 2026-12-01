class Sensor::Definitions::GridExportPower < Sensor::Definitions::Base
  value unit: :watt, range: (0..), category: :grid

  color background: 'bg-sensor-revenue'

  icon 'bolt'

  aggregations stored: %i[sum max], top10: true

  chart { |timeframe| Sensor::Chart::GridExportPower.new(timeframe:) }

  trend more_is_better: true
end
