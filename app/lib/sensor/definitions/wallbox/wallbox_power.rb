class Sensor::Definitions::WallboxPower < Sensor::Definitions::Base
  value unit: :watt, range: (0..), category: :consumer, nameable: true

  color background: 'bg-sensor-wallbox'

  icon 'car'

  aggregations stored: %i[sum max], top10: true

  home_pages :balance

  chart { |timeframe| Sensor::Chart::WallboxPower.new(timeframe:) }

  trend

  def costs_grid_sensor_name
    :wallbox_costs_grid
  end

  def costs_pv_sensor_name
    :wallbox_costs_pv
  end

  def bonus_sensor_name = :wallbox_bonus
end
