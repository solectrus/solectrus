# The stays of a car at the places on a day, also where it stood too short
# for a visit (see Place::VisitDetection), for the timeline of the day (see
# Car::DayTimeline).
class Car::DayTimeline::Stays
  # `readings` are the Car::DayTimeline::Readings of the day, `ends_at` is
  # the end of the data (see Car::DayTimeline#stops_at)
  def initialize(readings, ends_at:)
    @readings = readings
    @ends_at = ends_at
  end

  # [[from, to, Place], ...] of the stays of a car at a place, from its first
  # to its last reading there. A car that reports rarely can stand at a place
  # for less than a visit needs (see Place::VisitDetection), but it was there,
  # so the stay ends the drive there and starts the next one. A car that
  # reports often passes places on the road, so a stay needs the time for a
  # stop (see #long_runs). The readings within Car::Rules::PLACE_RADIUS of
  # each other are one stay, so only a stay asks for its place. The stay
  # takes the place of its first reading within the radius of one, because
  # its first reading can come at the arrival, still outside the radius.
  def of(car)
    return [] unless readings.stays?(car)

    long_runs(readings.positions(car), readings.of(car, :car_odometer)).filter_map do |run|
      place = run.lazy.filter_map { |_, latitude, longitude| Place.near(latitude, longitude, places) }.first
      [run.first.first, run.last.first, place] if place
    end
  end

  # The stays with their places, for the names that the admin sees
  def named(stays)
    places = Place.where(id: stays.map { it.last.id }).index_by(&:id)
    stays.map { |from, to, place| [from, to, places[place.id]] }
  end

  private

  attr_reader :readings, :ends_at

  # The runs of the positions within Car::Rules::PLACE_RADIUS of each other
  # in which the car can have stood for Car::Rules::MIN_STOP, up to the next
  # reading elsewhere (see #standing_time)
  def long_runs(positions, odometer)
    runs = positions.chunk_while { |(_, *before), (_, *after)| Geo.distance(*before, *after) <= Car::Rules::PLACE_RADIUS }.to_a
    left = [*runs.drop(1).map { it.first.first }, ends_at]
    runs.zip(left).filter_map { |run, left_at| run if standing_time(run.first.first, left_at, odometer) >= Car::Rules::MIN_STOP }
  end

  # The longest time in which the car can have stood between two times: the
  # rise of the odometer between them takes its time at
  # Car::Rules::MAX_ASSUMED_SPEED. So a car that reports every 15 minutes
  # and passes a place has no time left for a stop there. Without a reading of
  # the odometer, the car stood the whole time.
  def standing_time(from, to, odometer)
    rise = [Car::DayTimeline.odometer_rise(odometer, from, to) || 0, 0].max
    (to - from) - (rise.fdiv(Car::Rules::MAX_ASSUMED_SPEED) * 1.hour)
  end

  # The places, read once for all cars, without their stored address (see
  # Place#geocoding): a stay needs only where a place is
  def places = @places ||= Place.select(:id, :latitude, :longitude).to_a
end
