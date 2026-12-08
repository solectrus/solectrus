class Forecast::Component < ViewComponent::Base
  def initialize(days:)
    super()
    @days = days
  end

  attr_reader :days

  def show_outdoor_temp?
    Sensor::Config.exists?(:outdoor_temp_forecast)
  end

  # The strip of the electricity price, while the price varies over a day
  # (see Sensor::Chart::ElectricityRateForecast#supported?)
  def show_price_strip?
    timeframe = Timeframe.new("#{Date.current}..#{Date.current + (days - 1).days}")
    Sensor::Chart::ElectricityRateForecast.new(timeframe:).supported?
  end
end
