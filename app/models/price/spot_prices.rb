# The amounts of a dynamic price (see PriceDynamic), from its price sensor in
# InfluxDB, for each quarter hour. A collector like tibber-collector writes
# the gross price of each quarter hour, stamped at its start.
#
# A price holds until the next one, for at most the step of its collector:
# the time since the point before, from QUARTER up to HOLD. So the hourly
# prices of a collector fill their four quarter hours, and a collector that
# stops does not carry its last price on: the last price of a collector of
# quarter hours holds for its quarter hour alone. A quarter hour without a
# price has none, never the last known one.
#
# The money of an energy takes the billed amounts instead (see #billed): a
# quarter hour without a price there takes the mean of its day.
#
# A day reads its prices once, and #preload reads many days in one program.
#
# A dynamic entry picks one of the sensors of its name (see PriceDynamic).
# The schedule tells the sensor of a name on a date, so each sensor is read
# only over the days of its entries.
class Price::SpotPrices
  QUARTER = 15.minutes
  public_constant :QUARTER

  HOLD = 1.hour
  public_constant :HOLD

  # The start of the quarter hour of a time, in seconds since the epoch. The
  # quarter hours of InfluxDB start at the full quarter hours of UTC, which
  # are local ones as well.
  def self.quarter_seconds(time) = time.to_i - (time.to_i % QUARTER.to_i)

  # The starts of the quarter hours of a local day, 92 or 100 on a day with a
  # change of the daylight saving time
  def self.quarters_of(date) = quarters_between(date.in_time_zone, date.next_day.in_time_zone)

  # The starts of the quarter hours that a time range touches
  def self.quarters_between(from, to) = seconds_between(from, to).map { Time.zone.at(it) }

  # The starts of the quarter hours that a time range touches, in seconds
  # since the epoch, which need no time object for each quarter hour
  def self.seconds_between(from, to) = quarter_seconds(from).step(to.to_r.ceil - 1, QUARTER.to_i)

  # `sensor_of`: the sensor of a name on a date, nil without a dynamic
  # entry (see Price::Schedule#spot_prices)
  def initialize(sensor_of)
    @sensor_of = sensor_of
    @days = {}
    @billed = {}
  end

  # Reads the prices of the names on the dates in one program, each date
  # once
  def preload(names, dates)
    missing = names.map(&:to_s).product(dates.uniq).reject { @days.key?(it) }
    return if missing.empty?

    read(missing.map(&:first).uniq, missing.map(&:last).uniq).each { |key, quarters| @days[key] ||= quarters }
  end

  # { quarter start in seconds => amount } of a local day, without the
  # quarter hours that have no price
  def amounts(name, date)
    @days.fetch([name.to_s, date]) do
      preload([name], [date])
      @days[[name.to_s, date]]
    end
  end

  # The amount of the quarter hour of a time, nil without one
  def at(name, time)
    time = time.in_time_zone
    amounts(name, time.to_date)[self.class.quarter_seconds(time)]
  end

  # { quarter start in seconds => amount } of each quarter hour of a local
  # day, for the money of an energy. A quarter hour without a price takes
  # the mean of the prices of its day, so a gap of the collector costs the
  # usual price of the day instead of the money of the whole day. A day
  # without any price stays empty.
  def billed(name, date)
    @billed[[name.to_s, date]] ||= begin
      known = amounts(name, date)
      if known.empty?
        known
      else
        mean = known.values.sum / known.size
        self.class.seconds_between(date.in_time_zone, date.next_day.in_time_zone).index_with { known.fetch(it, mean) }
      end
    end
  end

  # The billed amount of the quarter hour of a time (see #billed), nil on a
  # day without any price
  def billed_at(name, time)
    time = time.in_time_zone
    billed(name, time.to_date)[self.class.quarter_seconds(time)]
  end

  # { date => [[minute, lowest, highest], ...] } of the points of a name in
  # windows, for a long timeframe that needs no amount of each quarter hour.
  # The minute of a window is the clock time of its start. `minutes` gives
  # the length of the windows of each date ({ date => minutes }), which
  # splits its local day into whole windows. A date without a sensor or
  # without points has no windows.
  #
  # InfluxDB calculates the extremes in its storage, which needs a source of
  # its own for each aggregate and no time zone: the windows of a run of
  # days start at local midnight through an offset instead.
  def extremes(name, minutes)
    runs = minutes.keys.sort.slice_when { |a, b| b != a.next_day || run_of(name, a, minutes) != run_of(name, b, minutes) }
    streams = runs.flat_map { extreme_streams(run_of(name, it.first, minutes), it.first, it.last) }
    return {} if streams.empty?

    sensors = runs.filter_map { run_of(name, it.first, minutes).first }.uniq
    rows = Sensor::Query::Helpers::Influx::FluxProgram.query(extremes_flux(streams), class_name: self.class.name, sensors:)
    windows_from(rows, minutes.keys.sort)
  end

  # The mean of the billed amounts of the quarter hours that a time range
  # touches, like a bucket of a chart of the money (see #billed). Nil if
  # one of them has no price.
  def mean(name, from, to)
    values = self.class.quarters_between(from, to).map { billed_at(name, it) }
    values.sum / values.size if values.any? && values.none?(&:nil?)
  end

  private

  # { [name, date] => { quarter start in seconds => amount } } of the names
  # on the dates
  def read(names, dates)
    keys = names.product(dates).to_h { |name, date| [[name, date], @sensor_of.call(name, date)] }
    sensor_dates = keys.compact.group_by(&:last).transform_values { |pairs| pairs.map { it.first.last }.uniq }
    sensor_dates.select! { |sensor, _| Sensor::Config.configured?(sensor) }
    points = sensor_dates.any? ? points_of(sensor_dates) : {}

    keys.to_h { |(name, date), sensor| [[name, date], quarters_from(points.fetch(sensor, []), date)] }
  end

  # { sensor => [[seconds, amount], ...] } sorted by time, over the runs of
  # the dates of each sensor, with the price before each run that can still
  # hold. The times are seconds since the epoch, which compare faster than a
  # time. Two sensors of one field read its rows twice, and a second point
  # at the same time would cut the hold of the price (see #hold_of).
  def points_of(sensor_dates)
    program = Sensor::Query::Helpers::Influx::FluxProgram
    ranges = sensor_dates.transform_values { |dates| program.day_ranges(dates).map { |from, to| [from - HOLD, to] } }
    lookup = Sensor::Query::Helpers::Influx::SensorFilter.lookup(sensor_dates.keys)
    rows = program.query(flux(ranges), class_name: self.class.name, sensors: sensor_dates.keys)

    result = Hash.new { |hash, key| hash[key] = [] }
    rows.each do |row|
      lookup[[row['_measurement'], row['_field']]].each { result[it] << [Time.iso8601(row['_time']).to_i, row['_value'].to_f] }
    end
    result.transform_values { it.sort_by(&:first).uniq(&:first) }
  end

  # The amount of each quarter hour of a day: the last price at or before
  # its start, within the hold of that price. The points span all dates of a
  # preload, so the walk starts at the last point before the day.
  def quarters_from(points, date)
    starts = self.class.seconds_between(date.in_time_zone, date.next_day.in_time_zone)
    index = last_index_at(points, starts.first)
    starts.each_with_object({}) do |start, result|
      index += 1 while index + 1 < points.size && points[index + 1].first <= start
      seconds, amount = points[index] if index >= 0
      result[start] = amount if seconds && start - seconds < hold_of(points, index)
    end
  end

  # The seconds that the point at the index holds: the step from the point
  # before, from QUARTER up to HOLD. Each point takes its own step, because
  # a source can change from hourly prices to quarter hours.
  def hold_of(points, index)
    return HOLD.to_i if index.zero?

    (points[index].first - points[index - 1].first).clamp(QUARTER.to_i, HOLD.to_i)
  end

  # The index of the last point at or before the seconds, by a binary
  # search, -1 without one
  def last_index_at(points, seconds)
    (points.bsearch_index { it.first > seconds } || points.size) - 1
  end

  # [sensor, minutes, offset] of a date: the days of a run share them. The
  # offset moves the windows from midnight of UTC to local midnight.
  def run_of(name, date, minutes)
    every = minutes[date]
    [@sensor_of.call(name, date), every, (-date.in_time_zone.utc_offset / 60) % every]
  end

  # The lowest and the highest point in each window of a run of days
  def extreme_streams((sensor, every, offset), first, last)
    return [] unless sensor && Sensor::Config.configured?(sensor)

    program = Sensor::Query::Helpers::Influx::FluxProgram
    range = program.range_args(first.in_time_zone, last.next_day.in_time_zone)
    filter = Sensor::Query::Helpers::Influx::SensorFilter.predicate([sensor])
    %w[min max].map do |function|
      "from(bucket: \"#{program.bucket}\") |> range(#{range}) |> filter(fn: #{filter}) " \
        "|> aggregateWindow(every: #{every}m, offset: #{offset}m, fn: #{function}, createEmpty: false, timeSrc: \"_start\") " \
        "|> set(key: \"_field\", value: \"#{function}\")"
    end
  end

  # Sorts the rows into the windows of their dates
  def windows_from(rows, dates)
    days = rows_by_day(rows, dates.map { it.in_time_zone.to_i })
    dates.zip(days).reject { it.last.empty? }.to_h do |date, windows|
      [date, clock_minutes(date, windows.keys).zip(windows.values).map(&:flatten)]
    end
  end

  # [{ offset in seconds => [lowest, highest] }, ...] of the days that
  # start at the seconds. Each row lies on one of the days, as the streams
  # read only their days. A row finds its day by a binary search over the
  # starts, which is faster than a time in the zone for each row. Time.new
  # parses the times of InfluxDB (RFC 3339) much faster than Time.iso8601.
  def rows_by_day(rows, starts)
    days = Array.new(starts.size) { {} }
    rows.each do |row|
      time = Time.new(row['_time']).to_i
      index = starts.bsearch_index { it > time }&.pred || (starts.size - 1)
      window = days[index][time - starts[index]] ||= [nil, nil]
      window[row['_field'] == 'min' ? 0 : 1] = row['_value'].to_f
    end
    days
  end

  # The minutes of the clock at offsets in seconds from local midnight. On
  # the day of a change of the daylight saving time the two differ after
  # the change.
  def clock_minutes(date, offsets)
    start = date.in_time_zone
    return offsets.map { it / 60 } if date.next_day.in_time_zone - start == 1.day

    offsets.map { (start + it).then { |time| (time.hour * 60) + time.min } }
  end

  def extremes_flux(streams)
    names = Array.new(streams.size) { "e#{it}" }
    <<~FLUX
      #{names.zip(streams).map { |name, stream| "#{name} = #{stream}" }.join("\n")}
      #{Sensor::Query::Helpers::Influx::FluxProgram.union(names)} |> keep(columns: ["_time", "_value", "_field"])
    FLUX
  end

  # A stream for each range of each sensor, with the rows of its sensor
  def flux(sensor_ranges)
    program = Sensor::Query::Helpers::Influx::FluxProgram
    filter = Sensor::Query::Helpers::Influx::SensorFilter
    streams =
      sensor_ranges.flat_map do |sensor, ranges|
        ranges.map { |from, to| "source(#{program.range_args(from, to)}) |> filter(fn: #{filter.predicate([sensor])}) |> keep(columns: [\"_time\", \"_value\", \"_field\", \"_measurement\"])" }
      end
    names = Array.new(streams.size) { "p#{it}" }

    <<~FLUX
      #{program.source(filter.predicate(sensor_ranges.keys))}
      #{names.zip(streams).map { |name, stream| "#{name} = #{stream}" }.join("\n")}
      #{program.union(names)}
    FLUX
  end
end
