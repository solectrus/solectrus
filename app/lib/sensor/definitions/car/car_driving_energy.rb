class Sensor::Definitions::CarDrivingEnergy < Sensor::Definitions::Base
  include Sensor::Definitions::CarDrivingChart

  value unit: :watt, category: :car

  color background: 'bg-sensor-car-consumption'

  trend
end
