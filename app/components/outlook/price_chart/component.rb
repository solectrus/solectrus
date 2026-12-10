# The chart of the electricity price below the forecast charts of the outlook
# (Sensor::Chart::ElectricityRateForecast). It drives the controller of
# ChartLoader, without its frame: the chart has no title and no button for
# the full screen.
class Outlook::PriceChart::Component < ViewComponent::Base
  def initialize(timeframe:)
    super()
    @chart = Sensor::Chart::ElectricityRateForecast.new(timeframe:)
  end

  attr_reader :chart

  def render? = chart.data.present?

  def label = Sensor::Registry[:electricity_rate].display_name

  def controller_data
    {
      controller: 'chart-loader--component',
      chart_loader__component_type_value: chart.type,
      chart_loader__component_unit_value: chart.unit,
      chart_loader__component_decimals_value: chart.decimals,
      chart_loader__component_scalable_value: false,
      chart_loader__component_currency_value: Currency.symbol,
    }
  end
end
