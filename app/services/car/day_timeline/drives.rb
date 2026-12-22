# The drives of a car on a day, from the readings of its odometer and of its
# state of charge (see Car::DayTimeline).
#
# The odometer tells that the car drove between two of its readings: from the
# reading before an increase to the reading with it. A car reports at a pace of
# its own, and the collectors differ too. Some write each change while the car
# drives. Others write the odometer of the start until the car stops, so the
# increase comes after the drive. A gap of more than MAX_DRIVE_GAP before an
# increase gives no start: the drive ended by its reading, and nothing tells
# when it began. Its distance at an assumed speed (see #assumed_duration) then
# gives it an assumed start, so a long drive does not show as short as a short
# one. The same holds after a shorter gap in which the car stood at a place,
# like a car that reports only when it parks: the drive away from the place took
# the end of the gap, not all of it.
#
# A car that reports only when it parks or wakes up sends nothing while it
# drives. Its drive then fills the whole time between two readings, which
# can be much longer than the drive. Where no reading lies within a drive
# and its distance needs less time at the assumed speed, the drive starts
# that time before its end. The earlier reading is only the earliest start.
#
# The state of charge falls while the car drives, also where the odometer
# stands still. So where it falls, it tells the start better: the drive
# starts where the state of charge began to fall without a pause. The
# increase of the odometer ends the drive, because a fall can also come
# while the car still drives. Only where the state of charge stood still
# after its last fall, before the increase, the car stood there and the
# odometer caught up late: the drive then ends with that fall. Drives that
# overlap then, like the parts of a long drive that the odometer split, are one
# drive. A fall of one point within a stop, like a visit of a place, is no
# drive. A fall over a long gap tells only that the drive lay in it. Where
# the odometer still stood within the first fall, the drive started after
# that reading. Where the state of charge fell already over a gap in the
# readings before the first fall, the drive started in the gap. A reading of
# the odometer shortly before, without a rise, tells that the car still stood
# then, so the drive starts there. Thus the line of the state
# of charge stays flat while the car stood.
#
# A car that reports its odometer only when it stops tells nothing of a
# drive that still runs. On the running day, a fall of the state of charge
# up to now without an increase of the odometer is therefore a drive up to
# now, without a distance.
#
# The state of charge reports at a pace of its own too, so it can stand still
# for a reading while the car drives. A pause of up to MAX_DRIVE_PAUSE between
# two drives therefore joins them, unless the car stood in it: a charge, a visit
# of a place or an odometer that stood still for MIN_STOP splits them, so a stop
# too short for a visit, like at a shop, keeps its drives apart. A pause that
# only the state of charge tells says too little to split a drive in the
# overview of a day.
#
# A car that stands does not drive, so a drive ends where a charge or a visit
# starts in its last ARRIVAL. A car reports late, like for the detection of the
# wallbox sessions (see Car::Rules::REPORT_LAG), so the reading with the
# increase can come some minutes after the car arrived and plugged in. ARRIVAL
# adds a bucket to this lag as a margin. The drive ends there before it joins
# another one, so two drives on both sides of an arrival stay apart, also where
# their times touch.
#
# A car can report the last part of a drive after the arrival, while it
# stands at the place. An increase that ends in the ARRIVAL after the
# start of a stop that still lasts is such a rest, where the stop starts in
# the ARRIVAL after the drive before it: its distance belongs to the drive
# that arrived, and it adds no drive. A car does not drive while
# it charges, so each increase within a charge is the rest of the drive
# that arrived at the charge, also after ARRIVAL.
#
# A drive never overlaps a charge that the car recorded: it ends where the
# charge starts and starts where the charge ends. A drive shorter than
# MIN_DRIVE_DISTANCE, like moving the car in front of the house, is no drive:
# its distance shows as 0 km. It counts after the drives are joined, so the
# short parts of a slow drive stay in it.
#
# Where a whole charge lies between two readings of the odometer, the distance
# can lie on both sides of it. It lies before the charge where the time there is
# enough at the assumed speed, or where the state of charge fell. Else it lies on
# the side with more time. After a gap of more than MAX_ESTIMATED_GAP, it lies
# after the charge. It never lies there where the car had to drive faster than
# MAX_DRIVE_SPEED, like with a reading that came only in the charge: the drive
# then ended where the charge starts, or is the rest of a drive that arrived
# there (see #beside_charge).
#
# A wrong reading of the odometer, like a 0 of an offline car, is left out
# (see Sensor::MeterReadings). A reading that steps back within the rounding
# of the meter adds no drive, because a drive counts from the highest
# reading before it. A larger step back that stays is a new source of the
# meter, so the drives count from there.
class Car::DayTimeline::Drives # rubocop:disable Metrics/ClassLength
  BUCKET = Sensor::Query::Helpers::Influx::DailyCurves::BUCKET
  private_constant :BUCKET

  # Rounding of the source (see Sensor::MeterReadings)
  TOLERANCE = Sensor::MeterReadings::TOLERANCE
  private_constant :TOLERANCE

  # `readings` are the [[Time, value], ...] of the odometer on the day.
  # `before` is the last reading before the day, or nil before the first
  # reading of the meter. `soc` are the readings of the state of charge on
  # the day, empty without the sensor. `stops` are the [from, to] where the
  # car stood, like its visits of places, and `charges` those of its
  # recorded charging sessions. `ends_at` is the end of the data, where a
  # charge runs on. On the `running` day, it is now, where a drive can run
  # on (see #ongoing).
  def initialize(readings, before: nil, soc: [], stops: [], charges: [], ends_at: nil, running: false) # rubocop:disable Metrics/ParameterLists
    @readings = Sensor::MeterReadings.new([*([before] if before), *readings]).call
    @soc = soc.sort_by(&:first)
    @charges = charges.sort_by(&:first)
    @stops = [*stops, *charges]
    @ends_at = ends_at
    @running = running
  end

  def call
    refined = [nil, *increases].each_cons(2).map { |before, increase| cut(beside_charge(refine(increase, after: before&.ended_at))) }
    drives = merge(refined).select { it.distance >= Car::Rules::MIN_DRIVE_DISTANCE }.map { stood(it) }
    ongoing([nil, *drives].each_cons(2).map { |before, drive| drive.unknown_start? ? assume(drive, before) : shorten(drive) })
  end

  private

  # The drive without a start from its distance (see #assumed_duration), not
  # before what tells the car was elsewhere: the drive before it, the reading
  # of the odometer before it, the end of a charge or an arrival
  def assume(drive, before)
    bounds = [
      before&.ended_at,
      stood_at(drive),
      *@charges.map(&:last).select { it <= drive.ended_at },
      arrival_before(drive),
    ]
    drive.with(assumed_at: [drive.ended_at - assumed_duration(drive.distance), *bounds.compact].max)
  end

  # The last reading of the odometer before the drive, where it still stood
  # at the start of the drive. A reading within a drive that joined a later
  # one, like the first report after a gap, tells only that the car drove
  # on.
  def stood_at(drive)
    reached = @readings.filter_map { |time, value| value if time <= drive.ended_at }.max
    return unless reached

    @readings.filter_map { |time, value| time if time < drive.ended_at && value <= reached - drive.distance + TOLERANCE }.max
  end

  # The drive from its distance, where it needs less time than the window of
  # the readings and no reading lies within it. A window that is too long
  # even for a slow drive stays (see Car::DayTimeline::Drive#window?).
  def shorten(drive)
    assumed_at = drive.ended_at - assumed_duration(drive.distance)
    return drive if assumed_at <= drive.start || drive.window? || reported_within?(drive)

    drive.with(assumed_at:)
  end

  def reported_within?(drive) = [*@readings, *@soc].any? { |time, _| time > drive.start && time < drive.ended_at }

  # The time a drive takes at its assumed average speed. A short drive leads
  # through town, a longer one also over country roads and the motorway, so
  # the speed grows with the distance: 20 km/h for 3 km, 29 km/h for 10 km
  # and 48 km/h for 40 km, up to MAX_ASSUMED_SPEED.
  def assumed_duration(distance)
    speed = [(Math.sqrt(distance) * 6) + 10, Car::Rules::MAX_ASSUMED_SPEED].min
    (distance.to_f / speed).hours
  end

  # A drive for each increase of the odometer, from the reading before it.
  # After a longer gap, the reading before it is only the earliest start.
  def increases
    highest = nil
    previous_time = nil

    @readings.each_with_object([]) do |(time, value), drives|
      if highest && value > highest
        drives << increase(previous_time, time, value - highest)
        highest = value
      end

      highest = value if highest.nil? || value < highest - TOLERANCE
      previous_time = time
    end
  end

  def increase(before, time, distance)
    gap = time - before
    Car::DayTimeline::Drive.new(started_at: (before if gap <= Car::Rules::MAX_DRIVE_GAP), earliest_at: (before if gap > Car::Rules::MAX_DRIVE_GAP && gap <= Car::Rules::MAX_ESTIMATED_GAP), ended_at: time, distance:)
  end

  # The drive as the state of charge tells it, where it fell before the
  # increase. A fall that ends the drive lies at most MAX_DRIVE_GAP before the
  # reading before the increase, so a fall of an earlier drive stays there. A
  # fall up to SOC_LAG after the end of the increase before, `after`, belongs to
  # that increase: the odometer counted that drive already. A fall after the
  # increase belongs to it only where its step starts before the increase, so
  # the drive does not start after its end.
  def refine(drive, after: nil)
    arrival = arrival_before(drive)
    from = [drive.start - Car::Rules::MAX_DRIVE_GAP, arrival].compact.max
    last = falls.rfind { fall_of?(it, drive, from, after) }
    return drive unless last

    # The falls one after the other, back to the reading before the first,
    # and not before the car arrived where the drive starts. A fall of the
    # increase before stays there.
    first = last
    first -= 1 while falls.include?(first - 1) && (arrival.nil? || @soc[first - 2].first >= arrival) && later?(first - 1, after)

    drive.with(started_at: fall_start(first, arrival, odometer_start_within(drive, @soc[first].first)), ended_at: end_at(drive, last))
  end

  # The drive on the side of the charges in its window where it had the time
  # (see the class)
  def beside_charge(drive)
    opened = opened_at(drive)
    inside = @charges.select { |from, to| from < drive.ended_at && to > opened }
    return drive if inside.empty?

    from = inside.first.first
    to = inside.last.last
    return after_charge(drive, from, to) if drove_after?(drive, opened, from, to)

    drove_before?(drive, opened, from) ? drive.with(ended_at: from) : drive.with(started_at: nil, earliest_at: nil, ended_at: from)
  end

  # The start of the window of the drive, or its end where nothing tells it
  def opened_at(drive) = drive.started_at || drive.earliest_at || stood_at(drive) || drive.ended_at

  # The drive after the charge. A start within the charge moves to its end.
  # Where the whole charge lies in the window, its end is only the earliest
  # start.
  def after_charge(drive, from, to)
    return drive if drive.unknown_start?

    drive.started_at&.>=(from) ? drive.with(started_at: to) : drive.with(started_at: nil, earliest_at: to)
  end

  # Whether the drive took place after the charge. After a long gap, it did
  # wherever a car can drive the distance in the time after the charge.
  def drove_after?(drive, opened, from, to)
    after = drive.ended_at - to
    return false if after < (drive.distance.to_f / Car::Rules::MAX_DRIVE_SPEED).hours

    drive.unknown_start? || (after > from - opened && !drove_before?(drive, opened, from))
  end

  # Whether the drive had its time between the reading and the charge, or the
  # state of charge fell there
  def drove_before?(drive, opened, charge_at)
    charge_at - opened >= assumed_duration(drive.distance) || falls.any? { @soc[it].first > opened && @soc[it].first <= charge_at }
  end

  # The start of the falls from the index of the first one: the reading
  # before it, or the reading of the odometer before a fall over a gap (see
  # #gap_start), not before the `bounds`
  def fall_start(first, *bounds)
    [[gap_start(first - 1), @soc[first - 1].first].compact.min, *bounds].compact.max
  end

  # The start of a drive in the gap before the reading at the index, where the
  # state of charge fell there by more than SOC_NOISE over more than
  # MAX_DRIVE_GAP: the last reading of the odometer in the gap, up to
  # MAX_DRIVE_GAP before the reading. The odometer did not rise there, so the
  # car still stood, like the reading before an increase (see #increase).
  # Without such a reading, the gap says too little, like a car that wakes up
  # only some minutes after it left.
  def gap_start(index)
    return unless index.positive?

    (before_time, before_value), (time, value) = @soc[index - 1], @soc[index]
    return if time - before_time <= Car::Rules::MAX_DRIVE_GAP || before_value - value <= Car::Rules::SOC_NOISE

    @readings.map(&:first).select { it > before_time && it < time && time - it <= Car::Rules::MAX_DRIVE_GAP }.max
  end

  # The drive that runs at now on the running day: the state of charge falls up
  # to MAX_DRIVE_PAUSE before now, but the odometer did not rise since, like an
  # odometer that reports only when the car stops. The drive runs until now,
  # without a distance. A fall up to SOC_LAG after the last drive belongs to
  # that drive, and the drive starts after the end of a charge. Where it joins
  # the last drive, like an odometer that reports less often than the state of
  # charge, that drive runs on with the distance so far.
  def ongoing(drives)
    drive = ongoing_after(drives.last&.ended_at) if @running && falling_at_end?
    return drives unless drive
    return [*drives, drive] unless drives.any? && one?(drives.last, drive)

    [*drives[...-1], drives.last.with(ended_at: @ends_at, ongoing: true)]
  end

  # The drive that runs at now after the end of the last drive, or nil
  def ongoing_after(before)
    first = first_of_last_falls(after: before&.+(Car::Rules::SOC_LAG))
    return unless first

    charged = @charges.map(&:last).select { it <= @soc[first].first }.max
    Car::DayTimeline::Drive.new(started_at: fall_start(first, before, charged), ended_at: @ends_at, distance: nil, ongoing: true)
  end

  # Whether the last fall lies up to MAX_DRIVE_PAUSE before the end of the data
  def falling_at_end? = @ends_at && falls.any? && @ends_at - @soc[falls.last].first <= Car::Rules::MAX_DRIVE_PAUSE

  # The index of the first of the last falls one after the other, all of
  # them after `after`, or nil where the last one lies before
  def first_of_last_falls(after:)
    later = ->(index) { after.nil? || @soc[index].first > after }
    return unless later.call(falls.last)

    first = falls.last
    first -= 1 while falls.include?(first - 1) && later.call(first - 1)
    first
  end

  # Whether the fall at the index belongs to the drive: it lies from `from`
  # up to SOC_LAG after the increase, its step starts before the increase,
  # and it lies more than SOC_LAG after the increase before, `after`
  def fall_of?(index, drive, from, after) = (from..(drive.ended_at + Car::Rules::SOC_LAG)).cover?(@soc[index].first) && @soc[index - 1].first <= drive.ended_at && later?(index, after)

  # Whether the fall at the index lies more than SOC_LAG after the increase
  # before, `after`
  def later?(index, after) = after.nil? || @soc[index].first > after + Car::Rules::SOC_LAG

  # The last fall where the state of charge stood still after it up to the
  # increase of the odometer: the car stood, and the odometer caught up
  # late. Without such a reading, a fall can come while the car still
  # drives, so the increase ends the drive.
  def end_at(drive, last)
    fall_at, value = @soc[last]
    stood = @soc[(last + 1)..].take_while { |time, _| time <= drive.ended_at }.any? { it.last >= value }
    stood ? fall_at : drive.ended_at
  end

  # The reading of the odometer before the increase, where it lies before
  # the end of the first fall: the car still stood there, so the drive
  # started after it. A reading after the first fall can repeat the value
  # of the start while the car drives, like an odometer that catches up
  # after the drive, so it tells nothing.
  def odometer_start_within(drive, fall_at)
    drive.started_at if drive.started_at && drive.started_at < fall_at
  end

  # The indexes of the readings of the state of charge below the reading before
  # them, with a gap of MAX_DRIVE_GAP at most. A fall of SOC_NOISE over more
  # than SOC_NOISE_TIME is no drive, like a cold battery while the car stands:
  # a short drive falls by a point within some minutes. A fall within a charge is
  # no drive either.
  def falls
    @falls ||= (1...@soc.size).select do |index|
      (before_time, before_value), (time, value) = @soc[index - 1], @soc[index]
      value < before_value && !noise?(before_value - value, time - before_time) && !charging?(before_time, time)
    end
  end

  def noise?(fall, gap) = gap > Car::Rules::MAX_DRIVE_GAP || (fall <= Car::Rules::SOC_NOISE && gap > Car::Rules::SOC_NOISE_TIME)

  def charging?(from, to) = @charges.any? { |started_at, ended_at| from >= started_at && to <= ended_at }

  # The last start of a stop before the drive, where the car arrived before
  # it drove on. A stop that starts in the last ARRIVAL of the drive is
  # where the drive arrives (see #cut).
  def arrival_before(drive) = @stops.map(&:first).select { it < drive.ended_at - Car::Rules::ARRIVAL }.max

  # Drives in the order of their end, one where they overlap or where a short
  # pause without a stop lies between them. An arrival between them keeps
  # them apart, also where their times touch, and so does a reading between
  # two windows (see #windows?). The rest of a drive after its arrival adds
  # its distance alone.
  def merge(drives)
    drives.sort_by(&:ended_at).each_with_object([]) do |drive, merged|
      before = merged.last
      if before && rest?(before, drive) then merged[-1] = before.with(distance: before.distance + drive.distance)
      elsif before && one?(before, drive) then merged[-1] = before.merge(drive)
      else merged << drive
      end
    end
  end

  def one?(before, after) = !arrival?(before, after) && !windows?(before, after) && (before.joins?(after) || pause?(before, after))

  # Whether both drives are windows (see Car::DayTimeline::Drive#window?) of
  # Car::Rules::MIN_DRIVE_DISTANCE at least: each one is a short drive within
  # its own window, and one window over both would hide the reading between
  # them. A shorter rest stays with the drive, so its distance counts.
  def windows?(before, after) = [before, after].all? { it.window? && it.distance >= Car::Rules::MIN_DRIVE_DISTANCE }

  def pause?(before, after) = before.joins?(after, pause: Car::Rules::MAX_DRIVE_PAUSE) && !stood_between?(before, after)

  # Whether the car stood in the pause between the drives: a stop lies in
  # it, or the readings of the odometer in it span MIN_STOP or more without
  # a rise
  def stood_between?(before, after)
    return true if @stops.any? { |from, to| from < after.start && to > before.ended_at }

    first, last = @readings.filter_map { |time, _| time if time.between?(before.ended_at, after.start) }.minmax
    first.present? && last - first >= Car::Rules::MIN_STOP
  end

  # The position of a report can come some seconds after its odometer, so a
  # stop counts up to Car::Rules::REPORT_SPREAD after the start of the drive
  # after, like where both drives touch
  def arrival?(before, after) = @stops.any? { |from, _| from.between?(before.ended_at, after.start + Car::Rules::REPORT_SPREAD) }

  # Whether the drive after an arrival is the rest of the drive before it:
  # the drive before arrived at the stop, which starts in the ARRIVAL after
  # its end, and the car still stands there. The rest ends in the ARRIVAL
  # after the start of the stop, or later within a charge. A stop that
  # starts later is where the drive after it arrived, like a drive without
  # a start after a long stay.
  def rest?(before, after)
    @stops.any? do |stop|
      from, to = stop
      from.between?(before.ended_at, [after.start, before.ended_at + Car::Rules::ARRIVAL].min) && to >= after.ended_at &&
        (after.ended_at <= from + Car::Rules::ARRIVAL || @charges.include?(stop))
    end
  end

  # The drive up to the first stop that starts in its last ARRIVAL, and
  # after its start
  def cut(drive)
    from = [drive.started_at || drive.earliest_at, drive.ended_at - Car::Rules::ARRIVAL].compact.max
    stop = @stops.map(&:first).select { it > from && it < drive.ended_at }.min
    stop ? drive.with(ended_at: stop) : drive
  end

  # A drive whose estimated start lies within a stop that lasts up to its
  # end, like a stay at a place: the car stood there, so the earliest start
  # tells nothing. The start is then assumed from the distance (see #assume).
  # The position of the report at the earliest start can come some seconds
  # after its odometer (see Car::Rules::REPORT_SPREAD).
  def stood(drive)
    return drive unless drive.estimated_start? && @stops.any? { |from, to| from <= drive.earliest_at + Car::Rules::REPORT_SPREAD && to >= drive.ended_at }

    drive.with(earliest_at: nil)
  end
end
