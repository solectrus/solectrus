# @label TrendOverview
# @logical_path features/trends
# @display ground canvas
# @display max_width 480px
#
# The trends of a home page as a grouped list, the first page of the sheet
# of the insights: per row the name of a sensor, its trend and a chevron to
# its insights. A month or a year shows the change of each sensor, the whole
# time its years as columns.
class TrendOverviewComponentPreview < ViewComponent::Preview
  # The overview with fixed rows instead of the totals of the periods
  Overview = Data.define(:groups, :page, :timeframe, :link_params)
  private_constant :Overview

  # A Trend with fixed values instead of the totals of two periods
  Trend = Data.define(:percent, :diff)
  private_constant :Trend

  # The years of the whole time, the first and the last one partial
  YEARS = (2021..2026).to_a.freeze
  private_constant :YEARS

  # Each group under its heading. A total, like the house consumption,
  # stands apart from the consumers below it.
  # @label Default
  def default
    overview(
      '2025-06',
      generation: [change(:inverter_power, percent: 12)],
      consumption: [change(:house_power, percent: 6), change(:heatpump_power, percent: -18), change(:wallbox_power, percent: 41)],
      grid_battery: [change(:grid_import_power, percent: -34), change(:grid_export_power, percent: 22)],
      quotas: [change(:autarky, diff: 4.2), change(:self_consumption_quote, diff: -1.5)],
      averages: [change(:outdoor_temp, diff: 1.3)],
    )
  end

  # The whole time shows the years of each row. The best year stands out in
  # green, the first and the running year are pale.
  # @label Whole time
  def whole_time
    overview(
      'all',
      generation: [years(:inverter_power, [4_100_000, 9_350_000, 9_820_000, 9_140_000, 10_060_000, 8_700_000])],
      consumption: [
        years(:house_power, [2_300_000, 4_900_000, 4_650_000, 4_480_000, 4_720_000, 3_950_000]),
        years(:heatpump_power, [1_200_000, 3_100_000, 2_850_000, 2_640_000, 2_910_000, 2_050_000]),
      ],
      quotas: [years(:autarky, [58, 66, 69, 71, 73, 76]), years(:self_consumption_quote, [41, 38, 40, 43, 42, 45])],
    )
  end

  # No sensor of the page has data in the periods, like on a new system
  # @label Empty
  def empty
    overview('2025-06')
  end

  private

  def overview(timeframe, **groups)
    render TrendOverview::Component.new(overview: Overview.new(groups:, page: :balance, timeframe: Timeframe.new(timeframe), link_params: {}))
  end

  def change(sensor_name, percent: nil, diff: nil)
    TrendOverview::Changes::Row.new(sensor: Sensor::Registry[sensor_name], trend: Trend.new(percent:, diff:))
  end

  def years(sensor_name, values)
    TrendOverview::Years::Row.new(sensor: Sensor::Registry[sensor_name], values: YEARS.zip(values).to_h, partial_years: [YEARS.first, YEARS.last])
  end
end
