class Outlook::Component < ViewComponent::Base
  # The zoom buttons (Ui::ZoomFrame) stand inside the chart area, this far
  # from its top right corner
  ZOOM_INSET = 8
  private_constant :ZOOM_INSET

  def initialize(days:)
    super()
    @days = days
  end

  attr_reader :days

  def show_outdoor_temp?
    Sensor::Config.exists?(:outdoor_temp_forecast)
  end

  # The chart of the electricity price, while the price varies over a day
  # (see Sensor::Chart::ElectricityRateForecast#supported?)
  def show_price_chart?
    return @show_price_chart if defined?(@show_price_chart)

    timeframe = Timeframe.new("#{Date.current}..#{Date.current + (days - 1).days}")
    @show_price_chart = Sensor::Chart::ElectricityRateForecast.new(timeframe:).supported?
  end

  # The share of the height of a column: three for the PV forecast, two for
  # the temperature, as the PV forecast tells more. The chart of the price
  # adds one share to the column of the PV forecast and takes a quarter of it
  # (see the template). A phone in landscape puts the columns side by side, in
  # equal widths.
  def grow(column)
    share =
      if column == :outdoor_temp then 'flex-[2]'
      elsif show_price_chart? then 'flex-[4]'
      else 'flex-[3]'
      end

    "#{share} max-lg:landscape:flex-1"
  end

  # Moves the zoom buttons of a chart into its chart area, whose top follows
  # the room above it (Sensor::Chart::Concerns::Forecast)
  def zoom_style(first:)
    top = first ? Sensor::Chart::Concerns::Forecast::NOW_LABEL_ROOM : Sensor::Chart::Concerns::Forecast::TOP_ROOM
    "--zoom-top: #{top + ZOOM_INSET}px; --zoom-right: #{ZOOM_INSET}px"
  end
end
