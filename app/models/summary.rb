# == Schema Information
#
# Table name: summaries
#
#  date       :date             not null, primary key
#  created_at :datetime         not null
#  updated_at :datetime         not null
#
# Indexes
#
#  index_summaries_on_updated_at  (updated_at)
#
class Summary < ApplicationRecord
  has_many :values,
           class_name: 'SummaryValue',
           dependent: nil, # will be deleted by foreign key cascade
           primary_key: :date,
           foreign_key: :date,
           inverse_of: :summary

  # TRUNCATE creates new empty files instead of reading the old rows, so a
  # reset also works when a data page on disk is corrupted.
  #
  # The records of a step that come from the build alone go too (see
  # Summary::Steps.derived). They have no foreign key to summaries, so each
  # one gets a TRUNCATE of its own.
  #
  # The `reason` is one of Summary::RebuildReason, or nil when there is nothing
  # to tell.
  def self.reset!(reason: nil)
    transaction do
      connection.execute(
        "TRUNCATE #{SummaryValue.quoted_table_name}, #{quoted_table_name}",
      )
      Summary::Steps.derived.each do |model|
        connection.execute("TRUNCATE #{model.quoted_table_name}")
      end
      Summary::RebuildReason.reset(reason)
    end
    Rails.cache.clear
  end

  # Removes the summaries of the given days, so the next build makes them
  # again. Each argument is a range or a list of days. Days without a summary
  # get no reason, because the change did not remove them.
  def self.invalidate!(*days, reason:)
    removed = days.reject { where(date: it).delete_all.zero? }
    Summary::RebuildReason.add(reason, removed.map { it.min..it.max })
  end

  # Whether every day of the dates has a summary, from the installation to
  # today. A cache of a figure over many days must not keep a figure from
  # days without a summary, like the days of a changed tariff while they
  # build again (see Price::Invalidation).
  def self.complete?(dates)
    from = [dates.begin, Rails.configuration.x.installation_date].compact.max
    to = [dates.end, Date.current].compact.min
    return true if from > to

    where(date: from..to).count == (to - from).to_i + 1
  end

  # Rails.cache.fetch, but the value goes into the cache only while every day
  # of the dates has a summary (see .complete?). Without them, the value is
  # computed each time, until the days are built again. A cached nil is a
  # value as well.
  def self.cache_fetch(key, dates:, **)
    Rails.cache.fetch(key, **) do
      value = yield
      # The return leaves the block before Rails.cache.fetch writes the value
      return value unless complete?(dates)

      value
    end
  end

  # The days of a figure over the whole time of the system
  def self.all_days = Rails.configuration.x.installation_date..Date.current

  # A summary is considered fresh when updated on the next day after 01:00
  # The one hour is to allow for late updates (e.g. a collector or
  # Power-Splitter stills sends data for yesterday shortly after midnight)
  REQUIRED_DISTANCE = 60 # minutes after beginning of the next day
  public_constant :REQUIRED_DISTANCE

  # A current day is considered fresh if the last update has just taken place.
  # This is the base tolerance for a single displayed day; for longer
  # timeframes it is scaled up (see #current_tolerance_minutes).
  CURRENT_TOLERANCE = 5 # minutes ago, per displayed day
  public_constant :CURRENT_TOLERANCE

  # Upper bound for the (scaled) current-day tolerance. Even for very long
  # timeframes (e.g. the running year) the current day is recomputed a few
  # times per day, so its last chart bar does not look frozen.
  MAX_CURRENT_TOLERANCE = 6.hours.in_minutes # minutes ago
  public_constant :MAX_CURRENT_TOLERANCE

  # How much of the timeframe is covered by an up-to-date summary, in percent.
  def self.fresh_percentage(timeframe)
    return if timeframe.now?

    from = timeframe.effective_beginning_date
    to = timeframe.effective_ending_date

    total_count = (to - from).to_i + 1
    fresh_count = total_count - missing_or_stale_days(from:, to:).length

    (fresh_count * 100.0 / total_count)
  end

  # The same question for a whole timeframe: which of its days have no summary
  # yet, or a stale one. "Now" and the hour-resolution timeframes are answered
  # from raw measurements, so they need no summaries at all. With a bonus of the
  # supplier, the rest of its period counts as well (see Bonus.days_to_build).
  #
  # A page that reads more days than it shows names them as `dates`, and a page
  # that does not show each bonus names its `bonuses`. The tolerance of the
  # running day stays the one of the timeframe.
  def self.missing_or_stale_days_for(timeframe, dates: nil, bonuses: Bonus.for_consumers)
    return [] if timeframe.now? || timeframe.hours?

    shown = timeframe.effective_dates
    days = Bonus.days_to_build(dates || shown, bonuses:)
    missing_or_stale_days(from: days.begin, to: days.end, current_tolerance: current_tolerance_minutes(from: shown.begin, to: shown.end))
  end

  def self.missing_or_stale_days(from:, to:, current_tolerance: current_tolerance_minutes(from:, to:))
    find_by_sql(
      [
        <<~SQL.squish,
          /* Generate a list of all days within the specified range
             and compare with existing summaries to find missing or stale entries */
          SELECT gs.date
          FROM generate_series(:from, :to, '1 day'::interval) AS gs(date)
          LEFT JOIN summaries s ON s.date = gs.date

          WHERE
            /* A day is considered MISSING when there is no summary for that date */
            s.date IS NULL

          OR
            /* A past day is considered STALE when updated before the end of that day + extra limit */
            s.date < :threshold_date
            AND s.updated_at < (s.date + INTERVAL :required_distance) AT TIME ZONE :time_zone AT TIME ZONE 'UTC'

          OR
            /* Today or a future day is considered STALE if the last update was beyond the allowed tolerance time */
            s.date >= :threshold_date
            AND s.updated_at < :current_tolerance_time
        SQL
        {
          from:,
          to:,
          time_zone: Time.zone.name,
          threshold_date:,
          current_tolerance_time: current_tolerance.minutes.ago,
          required_distance: "#{1.day.in_minutes + REQUIRED_DISTANCE} minutes",
        },
      ],
    ).pluck(:date)
  end

  # Acceptable staleness (in minutes) for the current day, scaled by the length
  # of the displayed timeframe. Recomputing the current day from InfluxDB is
  # expensive (especially on slow storage), so we only do it when it actually
  # matters for the view: in a day view the current day IS the whole chart, so
  # we stay at the base tolerance; in a year view it is just one of many bars,
  # so a much staler summary is acceptable. Capped by MAX_CURRENT_TOLERANCE.
  def self.current_tolerance_minutes(from:, to:)
    span_days = (to - from).to_i + 1
    [span_days * CURRENT_TOLERANCE, MAX_CURRENT_TOLERANCE].min
  end

  def fresh?(current_tolerance: CURRENT_TOLERANCE)
    threshold_time = date.beginning_of_day + 1.day + REQUIRED_DISTANCE.minutes

    updated_at >=
      (threshold_time.past? ? threshold_time : current_tolerance.minutes.ago)
  end

  def stale?(current_tolerance: CURRENT_TOLERANCE)
    !fresh?(current_tolerance:)
  end

  def self.threshold_date
    if REQUIRED_DISTANCE.minutes.ago.today?
      # We are beyond the required distance from yesterday. Only today is open.
      Date.current
    else
      # We are still within the early morning period. Yesterday is still open.
      Date.yesterday
    end
  end
end
