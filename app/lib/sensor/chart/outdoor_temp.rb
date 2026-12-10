class Sensor::Chart::OutdoorTemp < Sensor::Chart::MinmaxBase
  # The temperature forecast: dashed like every forecast and faint. The dark
  # colors of the scale vanish on the dark background, so the dark theme draws
  # it stronger. The forecast has fewer points than the grid of the chart, so
  # the line spans the empty points between them.
  FORECAST_STYLE = {
    borderDash: FORECAST_DASH,
    opacity: 0.35,
    darkOpacity: 0.8,
    spanGaps: true,
  }.freeze
  private_constant :FORECAST_STYLE

  def chart_sensor_names
    names = %i[outdoor_temp]
    names << :outdoor_temp_forecast if timeframe.today?

    Sensor::Config.sensors.filter_map do |sensor|
      sensor.name if sensor.name.in?(names)
    end
  end

  private

  def transform_data(data_values, sensor_name)
    return super unless sensor_name == :outdoor_temp_forecast

    # Set past values to nil (keeps timestamps but hides line in past)
    now = Time.current
    points =
      series.public_send(sensor_name, *aggregations_for_sensor(sensor_name))

    points.map do |time_key, value|
      normalize_timestamp(time_key) > now ? value : nil
    end
  end

  def style_for_sensor(sensor)
    if sensor.name == :outdoor_temp_forecast
      super.merge(fill: false, **FORECAST_STYLE)
    else
      super
    end
  end
end
