class Sensor::Data::Base
  # The aggregations a key can name, like [:house_power, :sum, :max]: the
  # stored ones of a day, and the weighted average of a trend (see
  # Sensor::Query::Helpers::Sql::DslBuilder#trend)
  AGGREGATIONS = %i[sum avg weighted_avg min max last].freeze
  public_constant :AGGREGATIONS

  # `times` maps a raw sensor name to the timestamp of its latest data point.
  # It is populated for "latest"-style reads (Sensor::Query::Latest) and lets
  # callers reason about per-sensor freshness; it defaults to {} otherwise.
  def initialize(raw_data, timeframe:, times: {})
    @raw_data = raw_data
    @timeframe = timeframe
    @times = times || {}
    # The snapshot timestamp is simply the newest of the per-sensor timestamps,
    # so there is a single source of truth (no separate `time` to keep in sync).
    @time = @times.values.compact.max
    validate!
  end

  attr_reader :timeframe, :raw_data, :time, :times

  # Timestamp of the latest data point for a single raw sensor, or nil.
  def time_for(sensor_name)
    times[sensor_name]
  end

  # The time of the reading that the value of a sensor comes from. A sensor
  # with a field of its own takes the time of this field, also when other
  # sensors correct its value, like house_power.
  def reading_time(sensor_name)
    return if times.empty?

    times[sensor_name] || calculated_reading_time(Sensor::Registry[sensor_name])
  end

  # The newest timestamp of a power sensor. The live view draws power, so this
  # tells its age. Another sensor, like the charge level of a car, can come
  # from a source that still delivers while the site is offline.
  def power_time
    @power_time ||= times.filter_map { |name, time| time if Sensor::Registry[name].unit == :watt }.max
  end

  def single?
    false
  end

  def series?
    false
  end

  def sensor_names
    # simplecov:disable
    raise NotImplementedError
    # simplecov:enable
  end

  # Adds a sensor value (a calculated one -- the stored sensors come in through
  # the constructor). The accessors read the names from raw_data, so the two
  # cannot drift apart.
  def store_sensor_value(sensor_name, value)
    raw_data[sensor_name] = value
    # The name list is derived from raw_data, which may just have gained a key.
    # A new key comes last, as it would on a rebuild of the list. A rebuild at
    # each calculated sensor of each data point costs too much. A new array, as
    # a caller may hold the old one.
    @sensor_names = [*@sensor_names, sensor_name] if @sensor_names&.exclude?(sensor_name)
  end

  # The unit of the sensor parses the raw value (see Sensor::Units)
  def convert_value(raw_value, sensor_name)
    return if raw_value.nil?

    Sensor::Units[Sensor::Registry[sensor_name].unit].parse(raw_value)
  end

  private

  # A calculated value is as old as the readings that it cannot do without.
  #
  # A consumer outside of house_power does not count beside another input, like
  # the heat pump in the COP: the chart holds its value until
  # Sensor::Query::Latest drops it (see Sensor::Chart::Base#live_hold_ms). The
  # series fills the gaps between its readings, which hides a slow cadence.
  def calculated_reading_time(sensor)
    return unless sensor.calculated?

    times = needed_reading_times(sensor)
    others = times.except(*Sensor::Config.house_power_excluded_sensors.map(&:name))
    (others.presence || times).values.min
  end

  # The inputs join from the newest to the oldest, until they give a value:
  # autarky needs the grid import, but a sum needs one of its parts only. Such a
  # sum keeps the value of an old part until Sensor::Query::Latest drops it.
  def needed_reading_times(sensor)
    inputs = sensor.dependencies(context: :influx)
    input_times = (inputs - [sensor.name]).index_with { reading_time(it) }.compact
    known = {}

    input_times.sort_by(&:last).reverse_each do |name, _|
      value = public_send(name) if respond_to?(name)
      next if value.nil?

      known[name] = value
      result = sensor.calculate(**inputs.index_with { known[it] }, context: :influx, sensor_names_with_data: known.keys)
      return input_times.slice(*known.keys) unless result.nil?
    end

    {}
  end

  # Each sensor reads as a method of its name, for example `data.house_power`.
  # A series builds one Single per data point, so a method per sensor and
  # object gave each point a class of its own. That was the main cost of a
  # long series.
  def method_missing(name, *args)
    return super if sensor_names.exclude?(name)

    get_sensor_value(name, args)
  end

  def respond_to_missing?(name, include_private = false)
    sensor_names.include?(name) || super
  end

  # Subclasses must implement this method
  def get_sensor_value(sensor_name, args)
    raise NotImplementedError
  end

  def validate!
    return if timeframe.is_a?(Timeframe)

    raise ArgumentError, "timeframe must be a Timeframe, got #{timeframe.class}"
  end
end
