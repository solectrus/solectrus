# The charging sessions of a day with the times in which they charged, for
# the timeline of the day (see Car::DayTimeline). The sessions come from the
# table, and their pauses and gaps from the curves of the wallbox.
class Car::DayTimeline::Charges
  BUCKET = Sensor::Query::Helpers::Influx::DailyCurves::BUCKET
  private_constant :BUCKET

  # `curves` are the ChargingSession::Curves of the day, `ends_at` is the end
  # of the data (see Car::DayTimeline#stops_at)
  def initialize(timeframe, cars, guest:, curves:, ends_at:)
    @timeframe = timeframe
    @cars = cars
    @guest = guest
    @curves = curves
    @ends_at = ends_at
  end

  # The charging sessions of the day, a running one marked (see
  # ChargingSession::Ongoing). A session belongs to the day of its start, but
  # a session that charged over midnight shows on the next day too.
  def sessions
    @sessions ||=
      ChargingSession
      .of_cars(@cars, guest: @guest)
      .effective
      .where(started_at: ...timeframe.beginning_of_next)
      .where('charging_sessions.started_at >= :beginning OR charging_sessions.ended_at > :beginning', beginning:)
      .order(:started_at)
      .to_a
      .tap { ChargingSession.mark_ongoing(it) if today? }
  end

  # A Car::DayTimeline::Charge for each session
  def all
    @all ||= sessions.map do |session|
      spans = charge_spans(session)
      Car::DayTimeline::Charge.new(session:, spans:, gaps: gaps_of(session, spans), bonus: bonus_of(session))
    end
  end

  def of(car) = all.select { it.session.car_id == car.id }

  def of_guest = all.select { it.session.car_id.nil? }

  private

  attr_reader :timeframe, :curves, :ends_at

  delegate :beginning, :today?, to: :timeframe

  # An energy without a grid share counts as grid energy, as in
  # ChargingSession::Cost
  def bonus_of(session)
    return 0.0 unless session.wallbox? && session.car_id && Bonus.in_use?

    @discount ||= Bonus::SessionDiscount.new(Range.new(*sessions.map(&:date).minmax))
    @discount.call(session.car_id, session.date, session.kwh.to_f, (session.kwh_grid || session.kwh).to_f)
  end

  # The gaps of the wallbox within the spans of a session at the wallbox. The
  # detection counts them to the charge (see
  # ChargingSession::Detection::Periods), but the curve has no power there.
  def gaps_of(session, spans)
    return [] unless session.wallbox?

    spans.flat_map { |from, to| wallbox_gaps.filter_map { |gap_from, gap_to| [[gap_from, from].max, [gap_to, to].min] if gap_from < to && gap_to > from } }
  end

  # [[from, to], ...] of the times of the day in which the collector of the
  # wallbox sent no data, each bucket over the 5 minutes before its end. The
  # bucket before a gap holds the last readings, and the time after them is
  # unknown too. Without power, it has nothing to draw, so the gap starts
  # with it, like a part of the detection.
  def wallbox_gaps
    @wallbox_gaps ||= begin
      powered = wallbox_curve(curves.wallbox).to_set { it.first.to_i }
      wallbox_curve(curves.wallbox_gaps)
        .map { |time, _| [time - BUCKET, time] }
        .chunk_while { |before, after| before.last >= after.first }
        .map { |run| [run.first.first, run.last.last] }
        .map { |from, to| [powered.include?(from.to_i) ? from : from - BUCKET, to] }
    end
  end

  # [[Time, W], ...] of the wallbox on the day, from its curves or its gaps
  def wallbox_curve(source) = source.dig(timeframe.date, :wallbox_power) || []

  # The times in which a session charged. A session at the wallbox can pause
  # while the car stays plugged in, like until the cheap tariff of the night.
  # Its parts with power follow the rules of the detection (see
  # ChargingSession::Detection::Periods), up to the end of the session: the
  # curves can hold a part that the build did not store yet. The session
  # stores the readings at its edges, which lie within the first and the
  # last bucket (see ChargingSession::Detection::Edges), so its pauses alone
  # stay on the edges of the buckets. Any other session charged over its
  # whole span. The spans end at the edges of the day.
  def charge_spans(session)
    from, to = span_of(session)
    parts = (wallbox_parts[bucket_start(session.started_at)]&.select { |start, _| start < to } if session.wallbox?).presence || [[from, to]]
    [from, *parts.flatten[1...-1], to].each_slice(2).map { |start, stop| [[start, beginning].max, [stop, timeframe.beginning_of_next].min] }
  end

  # The start of the bucket that holds the time, in seconds
  def bucket_start(time) = time.to_i - (time.to_i % BUCKET.to_i)

  # The start and the end of a session. A running session charges until now.
  # An offsite session without an end can have charged over the rest of its
  # day (see Car::DayTimeline#estimate).
  def span_of(session)
    return [session.started_at, session.ended_at] if session.ended_at && !session.ongoing?

    [session.started_at, ends_at]
  end

  # { start => [[from, to], ...] } of the periods of the wallbox on the day
  def wallbox_parts
    @wallbox_parts ||= ChargingSession::Detection::Periods.of(curves, timeframe.date).call.to_h { [it.from.to_i, it.parts] }
  end
end
