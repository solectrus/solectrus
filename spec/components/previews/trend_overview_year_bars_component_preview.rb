# @label TrendOverviewYearBars
# @logical_path features/trends
# @display ground canvas
# @display max_width 480px
#
# The years of a row in the overview of the whole time, one column per year,
# so the years of all rows line up. The best year stands out in green, a year
# that the data covers only partly is pale. A mouse over a column shows its
# year and its value.
class TrendOverviewYearBarsComponentPreview < ViewComponent::Preview
  # The years of the rows, the first and the running one partial
  YEARS = (2021..2026).to_a.freeze
  private_constant :YEARS

  # More is better for the generation, less for the consumption. A sum or a
  # percentage starts at zero. A temperature has no true zero and no best
  # year, so its columns start below its lowest year.
  # @label Kinds
  def kinds
    rows(
      [
        row(:inverter_power, [4_100_000, 9_350_000, 9_820_000, 9_140_000, 10_060_000, 8_700_000]),
        row(:house_power, [2_300_000, 4_900_000, 4_650_000, 4_480_000, 4_720_000, 3_950_000]),
        row(:autarky, [58, 66, 69, 71, 73, 76]),
        row(:outdoor_temp, [10.8, 9.6, 10.4, 11.1, 10.2, 11.6]),
      ],
    )
  end

  # A sensor added later has no columns for the years before, and its first
  # year is partial too. With fewer than two complete years, no year is the
  # best.
  # @label Missing years
  def missing_years
    rows(
      [
        row(:inverter_power, [4_100_000, 9_350_000, 9_820_000, 9_140_000, 10_060_000, 8_700_000]),
        row(:heatpump_power, [nil, nil, nil, 1_400_000, 3_050_000, 2_200_000], partial_years: [2024, 2026]),
        row(:wallbox_power, [nil, nil, nil, nil, 1_850_000, 1_600_000], partial_years: [2025, 2026]),
      ],
    )
  end

  private

  # The rows of a group of the overview, which lays out the columns
  def rows(rows)
    render_with_template(template: 'trend_overview_year_bars_component_preview/group', locals: { rows: })
  end

  def row(sensor_name, values, partial_years: [YEARS.first, YEARS.last])
    TrendOverview::Years::Row.new(sensor: Sensor::Registry[sensor_name], values: YEARS.zip(values).to_h, partial_years:)
  end
end
