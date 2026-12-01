# @label SegmentContainer
# @logical_path features/balance
# @display max_width 20rem
#
# A column of the power balance: its segments stacked by their share, each
# with its icon, its name and its value, and a title below. A segment links to
# its chart and explains its value in a tooltip. Segment::Component draws each
# segment.
class SegmentContainerComponentPreview < ViewComponent::Preview
  # The sources of a day: the battery and the grid above the PV
  # @label Day
  def default
    column(data: day_data, timeframe: Timeframe.day, sensors: %i[grid_import_power battery_discharging_power inverter_power], title: I18n.t('balance_sheet.left'))
  end

  # The uses of the current power: a small share gets a thin segment without
  # its text
  # @label Now
  def now
    column(data: now_data, timeframe: Timeframe.now, sensors: %i[house_power heatpump_power wallbox_power battery_charging_power grid_export_power], title: I18n.t('balance_sheet.right'))
  end

  # A segment with a block shows the block instead of its value, like the
  # inverters at night
  # @label With a block
  def with_block
    render_with_template(locals: { data: night_data, timeframe: Timeframe.now })
  end

  private

  def column(data:, timeframe:, sensors:, title:)
    render_with_template(template: 'segment_container_component_preview/column', locals: { data:, timeframe:, sensors:, title: })
  end

  def day_data
    PowerBalance.new(
      Sensor::Data::Single.new(
        {
          %i[inverter_power sum] => 21_400.0,
          %i[grid_import_power sum] => 3_200.0,
          %i[battery_discharging_power sum] => 4_100.0,
          %i[grid_export_power sum] => 9_800.0,
          %i[battery_charging_power sum] => 4_300.0,
          %i[house_power sum] => 8_900.0,
          %i[heatpump_power sum] => 3_400.0,
          %i[wallbox_power sum] => 2_300.0,
          %i[grid_costs sum] => 1.02,
          %i[grid_revenue sum] => 0.78,
          %i[house_costs sum] => 0.95,
          %i[heatpump_costs sum] => 0.41,
          %i[wallbox_costs sum] => 0.27,
        },
        timeframe: Timeframe.day,
      ),
    )
  end

  def now_data
    PowerBalance.new(
      Sensor::Data::Single.new(
        {
          inverter_power: 8_500.0,
          grid_import_power: 0.0,
          battery_discharging_power: 0.0,
          house_power: 2_150.0,
          heatpump_power: 1_480.0,
          wallbox_power: 3_600.0,
          battery_charging_power: 40.0,
          grid_export_power: 1_230.0,
          battery_soc: 64.0,
        },
        timeframe: Timeframe.now,
        times: { house_power: Time.current },
      ),
    )
  end

  def night_data
    PowerBalance.new(
      Sensor::Data::Single.new(
        { inverter_power: 0.0, grid_import_power: 450.0, house_power: 450.0 },
        timeframe: Timeframe.now,
        times: { house_power: Time.current },
      ),
    )
  end
end
