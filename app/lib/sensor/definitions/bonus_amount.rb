# The amount of a bonus of the supplier (see Bonus) on its own, as a positive
# value. It is a part of other costs already: a sensor of its own, like
# grid_base_fee, gives it from the very same query, so it splits these costs
# without drifting from them.
#
# An includer names the sensor with the costs that hold the bonus, and depends
# on their energy. The consumers and the energy costs come from that sensor, so
# both share the bonus out alike.
module Sensor::Definitions::BonusAmount
  # The sensor with the costs that hold the bonus - must be implemented by the
  # includer.
  def costs_sensor_name
    # simplecov:disable
    raise NotImplementedError, 'Definition must implement #costs_sensor_name'
    # simplecov:enable
  end

  delegate :bonus_categories, to: :costs_sensor

  def required_prices
    [:electricity]
  end

  # The amount of the bonus is fixed, no price applies to it
  def electricity_sensors = []

  # Nothing of its own, only the bonus. A day without energy costs has no bonus
  # in them, so it has none here: its NULL stays NULL.
  def sql_calculation
    with_bonus_sql("0 * #{costs_sensor.energy_costs_sql}", factor: 1)
  end

  # The values from InfluxDB have no bonus
  def calculate_with_prices(**)
    0.0
  end

  private

  def costs_sensor = Sensor::Registry[costs_sensor_name]
end
