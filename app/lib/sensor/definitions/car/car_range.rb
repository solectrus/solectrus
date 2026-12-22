class Sensor::Definitions::CarRange < Sensor::Definitions::Base
  include Sensor::Definitions::CarNumber

  value unit: :kilometer, range: (0..), category: :car

  color background: 'bg-sensor-wallbox'

  icon 'route'

  # A car reports a change of its state, often only while it is online,
  # so the value holds until the next reading
  state

  # A range of 0 is no reading, like a state of charge of 0 (see
  # CarBatterySoc). car_max_range divides the two, so both must hold their
  # last reading.
  readings above: 0

  # The daily average is what car_max_range is calculated from.
  aggregations stored: %i[avg], meta: %i[avg]
  summary_version '2026-12-22'

  requires_permission :car
end
