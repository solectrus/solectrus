# A lane of a car, or of the guest without a car. `charges` are its
# Charges, `soc_line` is the line of the state of charge, empty without the
# sensor. `visits` are the visits of places that the page may show, in the
# order of time. `plugged` are the [from, to] in which the car was plugged
# in but did not charge (see Car::DayTimeline::Plugged). `current_place`
# is the place where the car stands now, like in the live view, or nil
# (see Car::DayTimeline#current_place). `stays` are the [from, to, Place]
# in which the car reported its position at a place, also where it stood
# too short for a visit (see Car::DayTimeline::Stays).
Car::DayTimeline::Lane = Data.define(:car, :drives, :charges, :soc_line, :visits, :plugged, :current_place, :stays)

class Car::DayTimeline::Lane
  def initialize(plugged: [], current_place: nil, stays: [], **) = super

  def guest? = car.nil?

  def driving? = !guest? && car.sensor?(:car_odometer)

  def soc? = soc_line.any?

  # The state of charge at the time on the line: the last piece that holds
  # the time, so a step gives its new value
  def soc_at(time)
    segment = soc_line.rfind { time.between?(it.from, it.to) }
    return unless segment
    return segment.to_value if segment.to == segment.from

    segment.from_value + ((segment.to_value - segment.from_value) * (time - segment.from) / (segment.to - segment.from))
  end

  # The place where the drive started: the last visit that began before
  # it. A car reports its place late, so a visit can last until the car
  # arrives at the next place, and only its start is sure. A visit that
  # ended more than VISIT_REACH before the drive belongs to another drive. A
  # drive without a start began before its end. Without such a visit, the
  # last stay at a place before the start tells it.
  def origin(drive) = origin_visit(drive)&.place || origin_stay(drive)

  # The place where the drive ended: the visit after the one where it
  # started that starts closest to its end, VISIT_REACH away at most. A visit
  # that lasts past the end by more than the late report of an arrival
  # (see Car::Rules::ARRIVAL) saw the car back after the
  # drive: a round trip, whose stop was too short for a visit. Without such
  # a visit, the first stay at a place from the end tells it. The last
  # drive without either ends where the car stands now: a stop counts as a
  # visit only after Car::Rules::MIN_STAY. A drive that runs at now has no
  # goal yet.
  def goal(drive)
    return if drive.ongoing

    known_goal(drive) || (current_place if drive == drives.last)
  end

  # Whether the last drive has no visit or stay at a place at its goal
  def open_goal? = drives.any? && !drives.last.ongoing && known_goal(drives.last).nil?

  private

  def known_goal(drive) = visit_goal(drive) || goal_stay(drive)

  # The odometer and the position of one report can come some seconds
  # apart, so a stay counts up to Car::Rules::REPORT_SPREAD around
  # the start or the end of a drive
  def origin_stay(drive)
    latest = drive.start + Car::Rules::REPORT_SPREAD
    range = around(drive)
    stays.select { |from, _, _| range.cover?(from) && from <= latest }.max_by(&:first)&.last
  end

  def goal_stay(drive)
    earliest = drive.ended_at - Car::Rules::REPORT_SPREAD
    range = around(drive)
    stay = stays.select { |from, _, _| range.cover?(from) && from >= earliest }.min_by(&:first)
    stay.last if stay && stay.first - drive.ended_at <= Car::Rules::VISIT_REACH
  end

  def visit_goal(drive)
    origin = origin_visit(drive)
    return origin.place if origin && origin.ended_at > drive.ended_at + Car::Rules::ARRIVAL

    visit = visits_around(drive).select { origin.nil? || it.started_at > origin.started_at }.min_by { (it.started_at - drive.ended_at).abs }
    visit.place if visit && (visit.started_at - drive.ended_at).abs <= Car::Rules::VISIT_REACH
  end

  def origin_visit(drive)
    start = drive.start
    visits_around(drive)
      .select { it.started_at <= start && it.started_at < drive.ended_at && it.ended_at >= start - Car::Rules::VISIT_REACH }
      .max_by(&:started_at)
  end

  # The visits that began from the start of the drive before up to the
  # start of the drive after. A visit outside belongs to another drive,
  # like where the car stood too short for a visit between two drives.
  def visits_around(drive)
    range = around(drive)
    visits.select { range.cover?(it.started_at) }
  end

  # From the start of the drive before up to the start of the drive after.
  # Where both drives touch, the position at the goal can come some seconds
  # after that start (see Car::Rules::REPORT_SPREAD).
  def around(drive)
    index = drives.index(drive)
    return (nil..nil) unless index

    after = drives[index + 1]
    (drives[index - 1].start if index.positive?)..(after.start + Car::Rules::REPORT_SPREAD if after)
  end
end
