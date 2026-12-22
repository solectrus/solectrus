# The curves of the wallbox and of the cars on the days of a chunk of the
# daily build. The detection of the wallbox sessions
# (ChargingSession::Detection) and the proposals of the offsite sessions
# (ChargingSession::OffsiteDetection) read the same car sensors on the same
# days, so they share one program for them. Sensor::Summarizer gives both
# steps of a chunk the same object (see Summary::Steps.shared).
#
# The wallbox and the cars have a program each, and both run in the
# background as soon as a step needs them (see #start). The detection needs
# the curve of the wallbox first, for its periods and their energy, and the
# curves of the cars only at the end, for the car and the state of charge of
# a session. With one program for both, the detection waited for the curves
# of the cars before it could ask for the energy.
class ChargingSession::Curves
  WALLBOX = %i[wallbox_power wallbox_car_connected].freeze
  public_constant :WALLBOX

  CAR_ROLES = %i[car_battery_soc car_odometer car_connected car_latitude car_longitude].freeze
  private_constant :CAR_ROLES

  # How far the curves of a car on a day reach into the day before and the
  # day after. A charge over midnight needs the next morning (see
  # OffsiteDetection), and a late reading of a wallbox session needs
  # Car::Rules::READING_DISTANCE.
  MARGIN = 12.hours
  public_constant :MARGIN

  # Whether a value of the state of charge is a reading. Some collectors send
  # 0 while the car is offline, or a value above 100 for an error.
  def self.soc_reading?(value) = value.positive? && value <= 100

  # The sensors of the cars that the curves read, for each configured number
  def self.car_sensor_names
    Sensor::Cars.configured_numbers.flat_map { |number| CAR_ROLES.map { Sensor::Cars.sensor_name(it, number) } }
  end

  # `roles` are the sensors of the cars that the curves read, `margin` how
  # far they reach into the day before and the day after. `split` adds the
  # grid share of the wallbox, which the detection needs on the running day
  # alone, where the power splitter lags behind (see Detection#kwh_grid).
  # The timeline of a day needs none (see Car::DayTimeline). `reading_time`
  # gives the readings of the cars at their own time instead of the buckets,
  # for the drives of the timeline (see
  # Sensor::Query::Helpers::Influx::DailyCurves).
  def initialize(dates, cars: Car.configured, roles: CAR_ROLES, margin: MARGIN, split: dates.include?(Date.current), reading_time: false)
    wallbox = wallbox_requests(split:)
    car = car_request(dates, cars, roles, margin).merge(reading_time:)

    @wallbox = Concurrent::Promises.delay { query(dates, wallbox) }
    @gaps = Concurrent::Promises.delay { ended(query(dates, gap_requests)) }
    @cars = Concurrent::Promises.delay { query(dates, [car]) }
  end

  # Starts the programs of the wallbox and of the cars in the background, or
  # those of the cars alone
  def start(wallbox: true)
    if wallbox
      @wallbox.touch
      @gaps.touch
    end
    @cars.touch
  end

  # { date => { sensor_name => [[Time, value], ...] } } of the wallbox
  def wallbox = @wallbox.value!

  # { date => { sensor_name => [[Time, 0.0], ...] } }: the buckets of the
  # wallbox power without a reading, where its collector sent no data (see
  # Detection::Periods). They are few, so they need a program of their own
  # and not each bucket of 0 W in the curve of the wallbox. A bucket that has
  # not ended yet is no gap, so a charge on the running day does not reach
  # to midnight.
  def wallbox_gaps = @gaps.value!

  # { date => { sensor_name => [[Time, value], ...] } } of the cars. A
  # sensor of a car is a state, so its curve of each day starts with the
  # last reading before it (see Sensor::Query::Helpers::Influx::DailyCurves).
  def cars = @cars.value!

  private

  def query(dates, requests)
    Sensor::Query::Helpers::Influx::DailyCurves.new(dates, requests).call
  end

  # The curves without the buckets that end after now
  def ended(curves)
    now = Time.current
    curves.transform_values { |by_sensor| by_sensor.transform_values { |points| points.select { |time, _| time <= now } } }
  end

  # The curves of the wallbox, when the detection runs. A period needs the
  # buckets with power alone (see Detection::Periods). The grid share keeps
  # its buckets of 0 W, so a bucket without it is one that the power
  # splitter did not split yet.
  def wallbox_requests(split:)
    return [] unless ChargingSession::Detection.enabled?

    [
      { sensor_names: [:wallbox_power], positive: true },
      { sensor_names: [:wallbox_car_connected].select { Sensor::Config.configured?(it) } },
      *([{ sensor_names: [:wallbox_power_grid] }] if split && Sensor::Config.configured?(:wallbox_power_grid)),
    ]
  end

  def gap_requests
    return [] unless ChargingSession::Detection.enabled?

    [{ sensor_names: [:wallbox_power], empty: true }]
  end

  def car_request(dates, cars, roles, margin)
    days = dates.min..dates.max
    sensor_names = cars.select { it.active_during?(days) }.flat_map { |car| roles.map { car.sensor_name(it) } }

    { sensor_names: sensor_names.select { Sensor::Config.configured?(it) }, margin:, state: true }
  end
end
