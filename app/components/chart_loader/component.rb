class ChartLoader::Component < ViewComponent::Base
  # `year_comparison` is given rather than read from the controller, because
  # the forecast page renders this component too and has no such parameter.
  # It names the comparison ("by_month", "by_quarter"), or nothing at all.
  def initialize(
    sensor_name:,
    timeframe:,
    variant: nil,
    interval: nil,
    year_comparison: nil
  )
    super()
    @sensor = Sensor::Registry[sensor_name]
    @timeframe = timeframe
    @variant = variant
    @interval = interval
    @year_comparison = year_comparison
  end
  attr_reader :sensor, :timeframe, :variant, :interval, :year_comparison

  delegate :type,
           :data,
           :options,
           :blank?,
           :blank_message,
           :empty_axes?,
           :unit,
           :decimals,
           :scalable?,
           :permitted?,
           :permitted_feature_name,
           to: :chart

  # A chart that is empty as a normal state, like a day without a drive,
  # draws its grid and its time axis with the line of zero at the foot.
  # Without a value, Chart.js would place zero in the middle of a scale from
  # -1 to 1, so the empty chart has a fixed scale without numbers.
  def chart_options = empty_axes? ? options.deep_merge(scales: { y: { min: 0, max: 1, ticks: { display: false } } }) : options

  def currency
    Currency.symbol
  end

  def demo_url
    {
      controller: "#{helpers.controller_namespace}/home",
      sensor_name: sensor.name,
      timeframe:,
    }
  end

  def show_forecast_comment?
    chart.respond_to?(:forecast_deviation)
  end

  def zoom_interval
    return unless timeframe.day?

    '1m'
  end

  def chart
    @chart ||=
      if (comparison = Sensor::Chart::YearComparison.for(year_comparison))
        comparison.new(timeframe:, sensor_name: sensor.name)
      else
        # The selection of the page, like the cars of the car page
        sensor.chart(timeframe, variant:, **helpers.chart_options)&.tap do |c|
          c.interval = timeframe.day? ? interval : nil
        end
      end
  end
end
