# The readings of the cars on a day, for the timeline of the day (see
# Car::DayTimeline). They keep their own time (see #curves).
class Car::DayTimeline::Readings
  POSITION_ROLES = %i[car_latitude car_longitude].freeze
  private_constant :POSITION_ROLES

  # `ends_at` is the end of the data (see Car::DayTimeline#stops_at)
  def initialize(timeframe, cars, ends_at:)
    @timeframe = timeframe
    @cars = cars
    @ends_at = ends_at
  end

  # Starts the curves in the background. The positions load beside the
  # others (see #position_curves). `next_day` is whether to load the day
  # after too (see #around_day).
  def start(wallbox:, next_day:)
    curves.start(wallbox:)
    position_curves.start(wallbox: false)
    next_curves.start(wallbox: false) if next_day
  end

  # [[Time, value], ...] of a role of a car, from its reading before the day,
  # without the readings that repeat a stale state (see
  # Car::DayTimeline::StaleReadings)
  def of(car, role)
    stale = stale_of(car)
    readings_of(car, role).reject { |time, _| stale.any? { |from, to| time > from && time < to } }
  end

  # The readings of the day, the last one before the day at the start of the
  # day. Empty without the sensor.
  def of_day(car, role)
    before, points = of(car, role).partition { |time, _| time < beginning }
    [*([[beginning, before.last.last]] if before.any?), *points]
  end

  # The readings of a car from the last one before the day to the first one
  # after it, which tells of a charge after the last reading of the day
  def around_day(car, role)
    after = next_day_curve(car, role).find { it.first >= timeframe.beginning_of_next }
    [*of(car, role), after].compact
  end

  # [[Time, latitude, longitude], ...] of the readings of the position of a
  # car, each latitude with its longitude within Car::Rules::REPORT_SPREAD
  def positions(car)
    longitudes = of(car, :car_longitude)
    of(car, :car_latitude).filter_map do |time, latitude|
      index = longitudes.bsearch_index { |at, _| at >= time - Car::Rules::REPORT_SPREAD }
      at, longitude = longitudes[index] if index
      [time, latitude, longitude] if at && at <= time + Car::Rules::REPORT_SPREAD
    end
  end

  # Whether the positions of a car give stays. A stay only ends a drive,
  # and the drives come from the odometer (see Car::DayTimeline::Drives).
  def stays?(car) = car.located? && car.sensor?(:car_odometer)

  # The curves of the daily build on the day. Each one loads when the
  # timeline first reads it, or all at once after #start. The places come
  # from the visits, and the positions give the stays too short for a visit
  # (see #position_curves, and Car::DayTimeline#current_place for the latest
  # one). A curve of a car starts with its last reading before the day, so
  # the timeline needs no margin around the day. The readings of a car keep
  # their own time, because a bucket carries the end of its 5 minutes: a car
  # that reports when it leaves would start its drive up to 5 minutes late.
  def curves
    @curves ||= ChargingSession::Curves.new(
      [timeframe.date],
      cars: @cars,
      roles: %i[car_battery_soc car_odometer car_connected],
      margin: 0,
      split: false,
      reading_time: true,
    )
  end

  private

  attr_reader :timeframe, :ends_at

  delegate :beginning, :today?, to: :timeframe

  def readings_of(car, role)
    return [] unless car.sensor?(role)

    curve(car.sensor_name(role), POSITION_ROLES.include?(role) ? position_curves : curves)
  end

  def next_day_curve(car, role) = today? ? [] : next_curves.cars.dig(timeframe.date + 1, car.sensor_name(role)) || []

  def stale_of(car)
    @stale ||= {}
    @stale[car.id] ||= Car::DayTimeline::StaleReadings.new(odometer: readings_of(car, :car_odometer), soc: readings_of(car, :car_battery_soc), plug: readings_of(car, :car_connected)).call
  end

  # [[Time, value], ...] of a sensor of a car up to the end of the data, from
  # its reading before the day, in the time zone of the page. A collector
  # whose clock runs ahead can write a reading after now, which shows at now.
  def curve(name, source)
    (source.cars.dig(timeframe.date, name) || []).map { |time, value| [[time, ends_at].min.in_time_zone, value] }
  end

  # The curves of the day after, which only #around_day reads
  def next_curves
    @next_curves ||= ChargingSession::Curves.new([timeframe.date + 1], cars: @cars, roles: %i[car_battery_soc car_odometer], margin: 0, reading_time: true)
  end

  # The positions of the cars with stays on the day (see
  # Car::DayTimeline::Stays), in a program of their own: each sensor adds a
  # fixed time to a program, so the positions load beside the other curves after #start and add no time
  # to the page
  def position_curves
    @position_curves ||= ChargingSession::Curves.new([timeframe.date], cars: @cars.select { stays?(it) }, roles: POSITION_ROLES, margin: 0, reading_time: true)
  end
end
