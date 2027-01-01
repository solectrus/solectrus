# The days of the cars that only the admin sees: today and yesterday. A
# day shows when the cars drove and charged, so a recent day tells when
# someone is away from home. An older day is public, so a visitor without
# the admin login, like on the demo, sees the same page some days back.
# The live view stays public, because it shows no time of a drive. The rule
# applies to the sensors of a car on each page (see .apply_to?).
module Car::AdminOnlyDays
  COUNT = 2
  public_constant :COUNT

  # Whether the sensor tells when a car drove or charged. Each page that shows
  # such a sensor to a visitor leaves these days out.
  def self.apply_to?(sensor)
    sensor.is_a?(Sensor::Definitions::CarPageChart) || sensor.is_a?(Sensor::Definitions::CarNumber)
  end

  # Whether the timeframe has no public data: such a day, the last hours, or a
  # period that starts after the latest public day, like a new week
  def self.hide?(timeframe)
    timeframe.hours? || (!timeframe.now? && timeframe.effective_beginning_date > last_public_date)
  end

  # Whether the timeframe holds such a day, like the list of the sessions of
  # this week
  def self.overlap?(timeframe) = timeframe.all? || timeframe.ending >= beginning

  # The timeframe whose data a visitor sees: the same period, with its data up
  # to the latest public day (see Timeframe#max_date). The live view is public.
  def self.public_timeframe(timeframe)
    timeframe.now? ? timeframe : Timeframe.new(timeframe.original_string, max_date: last_public_date)
  end

  # The latest day that a visitor sees
  def self.last_public_date = Date.current - COUNT

  # The start of the first such day
  def self.beginning = last_public_date.next_day.beginning_of_day
end
