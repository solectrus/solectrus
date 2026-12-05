class Heatpump::PowerCard::Component < ViewComponent::Base
  def initialize(data:, timeframe:, css_class:)
    super()
    @data = data
    @timeframe = timeframe
    @css_class = css_class
  end

  attr_reader :data, :timeframe, :css_class

  def render?
    data.heatpump_power.present?
  end

  def link_url
    helpers.url_for(controller: 'home', sensor_name: 'heatpump_power', timeframe:)
  end

  def link_classes
    class_names(
      css_class,
      'grow min-w-0',
      'bg-tile px-3 py-3 md:px-4' => !timeframe.now?,
      'rounded-r-none' => !timeframe.now? && data.heatpump_costs,
    )
  end

  def link_data
    attrs = {
      turbo_prefetch: 'false',
      'stats-with-chart--component-target': 'current',
      'sensor-name': 'heatpump_power',
      value: data.heatpump_power,
      time: data.time.to_i,
      action: 'stats-with-chart--component#loadChart',
      stats_with_chart__component_sensor_name_param: 'heatpump_power',
      stats_with_chart__component_chart_url_param:
        helpers.heatpump_charts_path(sensor_name: 'heatpump_power', timeframe:),
    }
    if show_tooltip?
      attrs.merge!(
        controller: 'tooltip',
        tooltip_placement_value: 'bottom',
        tooltip_force_tap_to_close_value: false,
        tooltip_touch_value: 'long',
        # With the permission, a phone opens the insights in place of the
        # tooltip (see SensorPathHelper#sensor_insights_path)
        tooltip_sheet_url_value: helpers.sensor_insights_path(Sensor::Registry[:heatpump_power], timeframe:),
      )
    end
    attrs
  end

  def show_ratio_bar?
    !timeframe.now? && grid_ratio
  end

  alias show_tooltip? show_ratio_bar?

  def power_pv_ratio
    100 - grid_ratio
  end

  def grid_ratio
    return @grid_ratio if defined?(@grid_ratio)

    @grid_ratio = data.heatpump_power_grid_ratio
  end

  # Parts and total share one unit and one rounding, so they visibly add up.
  # With tiers of the tariff, the parts are the PV share and the tiers of the
  # grid share (see Price::TierEnergy), and the grid share is their sum.
  def tooltip_values
    @tooltip_values ||=
      RoundedSum.new(
        tiers ? [tier_sources.first.last, *tiers.map(&:last)] : [data.heatpump_power_pv, data.heatpump_power_grid],
        unit: :watt,
        context: :total,
        precision: 3,
        scaling: data.heatpump_power,
      )
  end

  # The rows of the tooltip: the PV share and the grid share as a sum, then
  # the tiers of the grid share below it
  def tooltip_rows
    pv, *rest = tooltip_values.parts
    grid = tiers ? rest.sum : rest.first
    [
      { bg: 'bg-sensor-pv', label: I18n.t('splitter.pv_short'), value: pv, operator: '' },
      { bg: 'bg-sensor-grid', label: I18n.t('splitter.grid_short'), value: grid, operator: '+' },
      *tiers.to_a.zip(rest).map { |(_, name, _), value| { label: name || I18n.t('splitter.without_tiers'), value:, operator: '', part: true } },
    ]
  end

  private

  def tier_sources
    return @tier_sources if defined?(@tier_sources)

    @tier_sources = Price::TierEnergy.of_consumer(timeframe, :heatpump_power).sources(data.heatpump_power)
  end

  # The tiers of the grid share as [:grid, name, energy], nil without tiers
  def tiers = tier_sources&.drop(1)
end
