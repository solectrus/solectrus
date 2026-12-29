# The day of the selected cars, for the overview of a day on the car page
# (see Car::DayTimeline::Component): for each car its drives, its charging
# sessions and the line of its state of charge. The guest has its sessions
# alone, for the guest and for "all".
#
# The sessions come from the table, like the figures above (see
# Car::Report). The drives come from the odometer and the state of charge
# (see Car::DayTimeline::Drives), the line from the readings of the state of
# charge (see Car::DayTimeline::SocLine). The curves of the wallbox are
# those of the daily build (see ChargingSession::Curves), so a pause of a
# charge follows the rules of the detection. The readings of the cars keep
# their own time (see Car::DayTimeline::Readings). A car with a location has
# its visits of places (see Place::VisitDetection), which the admin sees as
# the start and the goal of each drive.
#
# The parts of a day have a class each: Readings has the curves of the cars,
# Charges the sessions with their times, and Stays the stops at the places.
# This class puts them together into a Lane for each car.
class Car::DayTimeline
  # [[from, to], ...] of the spans without the times of the cuts. A cut
  # without a length, like a drive without a start, cuts nothing.
  def self.without(spans, cuts)
    cuts.select { |from, to| to > from }.reduce(spans) do |rest, (cut_from, cut_to)|
      rest.flat_map do |from, to|
        next [[from, to]] if cut_to <= from || cut_from >= to

        [[from, cut_from], [cut_to, to]].select { |start, stop| stop > start }
      end
    end
  end

  # The rise of the odometer between two times, each from the last reading up
  # to it, or nil without a reading. The odometer of a report can come some
  # seconds after its other readings (see Car::Rules::REPORT_SPREAD).
  def self.odometer_rise(odometer, from, to)
    before, after = [from, to].map do |time|
      index = odometer.bsearch_index { |at, _| at > time + Car::Rules::REPORT_SPREAD } || odometer.size
      odometer[index - 1].last if index.positive?
    end
    after - before if before && after
  end

  # Only the admin sees the places of a car, like on the chart of the
  # distance
  def initialize(timeframe, cars, guest: false, admin: false)
    @timeframe = timeframe
    @cars = cars
    @guest = guest
    @admin = admin
  end

  attr_reader :timeframe

  # Starts the curves of the day in the background, so they load while the
  # page renders the figures above the timeline. Only a wallbox session
  # needs the curves of the wallbox (see Car::DayTimeline::Charges).
  def start
    tap do
      sessions = charges.sessions
      readings.start(wallbox: sessions.any?(&:wallbox?), next_day: @admin && sessions.none? && !today? && soc_sensors?)
    end
  end

  # Whether a time is the end of the data on the running day, so that what
  # ends there still runs, like the time plugged in
  def now?(time) = today? && time >= stops_at

  # Whether the readings rule out a charge of each car on the day (see
  # Car::DayTimeline::NoCharge)
  def charge_ruled_out? = soc_sensors? && @cars.all? { no_charge?(it) }

  # A lane for each car, and one for the guest sessions of the day. "all"
  # leaves out the guest on a day without a guest session.
  def lanes
    @lanes ||= [*@cars.map { car_lane(it) }, guest_lane].compact
  end

  private

  delegate :beginning, :today?, to: :timeframe

  # Whether each car has the sensor that can rule out a charge
  def soc_sensors? = @cars.any? && @cars.all? { it.sensor?(:car_battery_soc) }

  def no_charge?(car)
    odometer = readings.around_day(car, :car_odometer) if car.sensor?(:car_odometer)
    NoCharge.new(soc: readings.around_day(car, :car_battery_soc), odometer:, today: today?).call
  end

  # The end of the data: now on the running day, the same now for the whole
  # timeline
  def stops_at = @stops_at ||= [timeframe.beginning_of_next, Time.current].min

  def readings = @readings ||= Readings.new(timeframe, @cars, ends_at: stops_at)

  def charges = @charges ||= Charges.new(timeframe, @cars, guest: @guest, curves: readings.curves, ends_at: stops_at)

  def stays = @stays ||= Stays.new(readings, ends_at: stops_at)

  # Driving and charging never overlap. A drive gives way to a charge that
  # the car recorded (see Car::DayTimeline::Drives), and an estimated charge
  # gives way to a drive (see #estimate).
  def car_lane(car)
    soc = readings.of_day(car, :car_battery_soc)
    plug = readings.of_day(car, :car_connected)
    recorded, estimated = charges.of(car).partition { !it.estimated? }
    car_stays = stays.of(car)
    drives = drives_of(car, soc, recorded, car_stays)
    car_charges = [*recorded, *estimated.map { estimate(it, soc:, plug:, drives:, recorded:) }].sort_by { it.span.first }

    lane = Lane.new(
      car:,
      drives:,
      charges: car_charges,
      soc_line: soc_line(soc, drives, car_charges),
      visits: (@admin ? visits_of(car) : []),
      plugged: plugged_of(plug, car_charges, drives),
      stays: (@admin ? stays.named(car_stays) : []),
    )
    @admin && today? && lane.open_goal? ? lane.with(current_place: current_place(car)) : lane
  end

  # The place at the latest position of the car, like in the live view (see
  # Car::Live), or nil on the road. The build writes a visit only after
  # Car::Rules::MIN_STAY, so on the running day the last drive can end at a
  # place that has no visit yet. The build also makes the place itself, so
  # a new position takes the town that the live view found there, as a place
  # that is not saved.
  def current_place(car)
    return unless Sensor::Cars.located?(car.id)

    location = Car::Live.new([car]).states.sole.location
    return unless location

    Place.near(*location) || town_at(*location)
  end

  # An unsaved place with the town at a location, from the cache of the live
  # view (see Place.known_name_at), or nil before its first answer
  def town_at(latitude, longitude)
    name = Place.known_name_at(latitude, longitude)
    Place.new(latitude:, longitude:, name:) if name
  end

  # The charge of an offsite session without an end where the signs of its
  # car tell it, from the readings of the rest of the lane (see
  # Car::DayTimeline::OffsiteEstimate). It charged before the next session of
  # the car. Without a time free of drives and other charges, it keeps the
  # rest of its day.
  def estimate(charge, soc:, plug:, drives:, recorded:)
    from, to = charge.span
    to = [to, *charges.of(charge.session.car).map { it.session.started_at }.select { it > from }].min
    span = OffsiteEstimate.new(from:, to:, soc:, plug:, drives: drives.map(&:span), charges: recorded.map(&:span)).call
    span ? charge.with(spans: [span]) : charge
  end

  def guest_lane
    return unless @guest

    guest_charges = charges.of_guest
    Lane.new(car: nil, drives: [], charges: guest_charges, soc_line: [], visits: []) if guest_charges.any? || @cars.empty?
  end

  # The car stood from the start to the end of each recorded charge, also in
  # a pause of the charge, and while it visited a place. So a pause with such
  # a stop splits two drives, and a drive never overlaps a recorded charge
  # (see Car::DayTimeline::Drives). The visits tell this to each viewer,
  # without their places, and so do the stays, where the car stood too short
  # for a visit.
  def drives_of(car, soc, charges, stays)
    return [] unless car.sensor?(:car_odometer)

    before, odometer = readings.of(car, :car_odometer).partition { |time, _| time < beginning }
    stops = [*visits_of(car).map { [it.started_at, it.ended_at] }, *stays.map { |from, to, _| [from, to] }]
    Drives.new(odometer, before: before.last, soc:, stops:, charges: charges.map(&:span), ends_at: stops_at, running: today?).call
  end

  # The line from the value at the start of the day to now or the end of the
  # day. A rise follows the times where the car charged.
  def soc_line(soc, drives, charges)
    return [] if soc.empty?

    SocLine.new(
      soc,
      ends_at: stops_at,
      drives: drives.map { [*it.span, it.distance] },
      charges: charges.flat_map(&:spans),
    ).call
  end

  # The times in which the car was plugged in but did not charge, from the
  # readings of its plug. A drive within a charge ends no time plugged in,
  # because the car stayed plugged in for the charge.
  def plugged_of(plug, charges, drives)
    Plugged.new(plug, ends_at: stops_at, charges: charges.map(&:span), drives: drives.map(&:span)).call
  end

  def visits_of(car) = visits.select { it.car_id == car.id }

  # The visits of the day
  def visits
    @visits ||=
      PlaceVisit
      .where(car_id: @cars.map(&:id), date: timeframe.date)
      .order(:started_at)
      .preload(:place)
      .to_a
  end
end
