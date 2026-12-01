# @label SensorValue
# @logical_path components/content
class SensorValueComponentPreview < ViewComponent::Preview
  # @!group Power Sensors

  def inverter_power_watts
    data = data_example(inverter_power: 750)
    render Sensor::Value::Component.new(data, :inverter_power)
  end

  def inverter_power_kilowatts
    data = data_example(inverter_power: 2500)
    render Sensor::Value::Component.new(data, :inverter_power)
  end

  def inverter_power_energy_context
    data = data_example(inverter_power: 15_000)
    render Sensor::Value::Component.new(data, :inverter_power, context: :total)
  end

  # @!group Temperature Sensors

  def outdoor_temperature_negative
    data = data_example(outdoor_temp: -5.2)
    render Sensor::Value::Component.new(data, :outdoor_temp)
  end

  # @!group Percentage Sensors

  def autarky_percentage
    data = data_example(autarky: 85.3)
    render Sensor::Value::Component.new(data, :autarky)
  end

  # @!group Currency Sensors

  def grid_costs
    data = data_example(grid_costs: 123.45)
    render Sensor::Value::Component.new(data, :grid_costs)
  end

  # @!group Weight Sensors (CO2)

  def co2_reduction_tons
    data = data_example(co2_reduction: 2_500_000)
    render Sensor::Value::Component.new(data, :co2_reduction)
  end

  # @!group Boolean Sensors

  def wallbox_car_connected_true
    data = data_example(wallbox_car_connected: true)
    render Sensor::Value::Component.new(data, :wallbox_car_connected)
  end

  # @!group String Sensors

  def system_status
    data = data_example(system_status: 'CHARGING')
    render Sensor::Value::Component.new(data, :system_status)
  end

  # @!group Unitless Sensors

  def heatpump_cop
    data = data_example(heatpump_cop: 3.2)
    render Sensor::Value::Component.new(data, :heatpump_cop)
  end

  # @!group Edge Cases

  def nil_value
    data = data_example(system_status: nil)
    render Sensor::Value::Component.new(data, :system_status)
  end

  # @!group Styling

  def with_negative_signal
    data = data_example(grid_import_power: 1500)
    render Sensor::Value::Component.new(
             data,
             :grid_import_power,
             class: 'text-signal-negative',
           )
  end

  # @!group Negative Values

  def with_negative
    data = data_example(opportunity_costs: 23.45)

    render Sensor::Value::Component.new(data, :opportunity_costs, sign: :negative)
  end

  # @!endgroup

  private

  def data_example(hash)
    Sensor::Data::Single.new(hash, timeframe: Timeframe.day)
  end
end
