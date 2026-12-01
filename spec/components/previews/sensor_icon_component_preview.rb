# @label SensorIcon
# @logical_path frame
# @display max_width 640px
#
# The icon of a sensor, as its definition names it. Some icons follow the
# data, like the battery, which shows its charge.
class SensorIconComponentPreview < ViewComponent::Preview
  # The data of a battery with a fixed charge
  Charge = Data.define(:battery_soc)
  private_constant :Charge

  # @label Sensors
  def sensors
    icons(
      %i[inverter_power house_power grid_import_power heatpump_power wallbox_power savings co2_reduction].map do |name|
        sensor = Sensor::Registry[name]
        [sensor.display_name, sensor, nil]
      end,
    )
  end

  # The battery from empty to full
  # @label Battery charge
  def battery
    sensor = Sensor::Registry[:battery_soc]

    icons([10, 25, 50, 75, 95].map { [ActiveSupport::NumberHelper.number_to_percentage(it, precision: 0), sensor, Charge.new(it)] })
  end

  private

  def icons(items)
    render_with_template(template: 'sensor_icon_component_preview/icons', locals: { items: })
  end
end
