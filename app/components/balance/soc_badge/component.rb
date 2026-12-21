# The state of charge of the home battery and of the one car in use (see
# Balance::StatsNow::Component#car), with the plug of the car
class Balance::SocBadge::Component < ViewComponent::Base
  def initialize(data:, car:, car_connected:, timeframe:)
    super()
    @data = data
    @car = car
    @car_connected = car_connected
    @timeframe = timeframe
  end
  attr_reader :data, :car, :car_connected, :timeframe

  delegate :battery_soc, to: :data
  def car_soc = data.public_send(car_sensor_name)

  def percent
    [battery_soc, car_soc].max
  end

  # The icon of the car fades without a car at the wallbox
  def car_icon_class
    car_connected == false ? 'text-faint' : 'text-muted'
  end

  def car_sensor_name = car.sensor_name(:car_battery_soc)

  # A tap loads the chart of the state of charge, like any value of the
  # power balance
  def chart_data(sensor_name)
    {
      turbo_prefetch: 'false',
      **StatsWithChart::Component.live_value_data(data, sensor_name),
      action: 'stats-with-chart--component#loadChart',
      stats_with_chart__component_sensor_name_param: sensor_name,
      stats_with_chart__component_chart_url_param: balance_charts_path(sensor_name:, timeframe:),
    }
  end

  def color_class(sensor_name, value)
    sensor = Sensor::Registry[sensor_name]
    sensor.color_text(value: value.round) || 'text-muted'
  end
end
