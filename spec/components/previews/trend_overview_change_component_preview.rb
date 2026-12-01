# @label TrendOverviewChange
# @logical_path features/trends
# @display ground canvas
# @display max_width 480px
#
# The change of a row in the overview of a month or a year: a bar on a track
# around zero and the change as a figure
class TrendOverviewChangeComponentPreview < ViewComponent::Preview
  # A Trend with fixed values instead of the totals of two periods
  Trend = Data.define(:percent, :diff)
  private_constant :Trend

  # @label Default
  def default
    rows([row(:inverter_power, percent: 12)])
  end

  # Better in green and worse in red, a sensor without better or worse in
  # gray, and a change beyond the scale with a break in the bar
  # @label Ratings
  def ratings
    rows(
      [
        row(:inverter_power, percent: 12),
        row(:house_power, percent: 6),
        row(:grid_import_power, percent: -34),
        row(:heatpump_heating_power, percent: -20),
        row(:grid_export_power, percent: 85),
      ],
    )
  end

  # A percentage changes in points, a temperature by its difference, which
  # has no place on the scale
  # @label Points and differences
  def kinds
    rows([row(:autarky, diff: 4.2), row(:outdoor_temp, diff: 1.3), row(:outdoor_temp, diff: -0.8)])
  end

  # A change that rounds to zero shows a dot. Without a value to compare
  # with, the track stays empty.
  # @label Same and missing
  def same_and_missing
    rows([row(:house_power, percent: 0.3), row(:autarky, diff: 0.2), row(:outdoor_temp, diff: 0.02), row(:inverter_power)])
  end

  private

  # The rows of a group of the overview, which lays out the columns
  def rows(rows)
    render_with_template(
      template: 'trend_overview_change_component_preview/group',
      locals: { rows: },
    )
  end

  def row(sensor_name, percent: nil, diff: nil)
    TrendOverview::Changes::Row.new(sensor: Sensor::Registry[sensor_name], trend: Trend.new(percent:, diff:))
  end
end
