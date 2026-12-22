# The time of day as the timeline of a day writes it (see
# Car::DayTimeline::Component), and whether a time lies at an edge of the
# local day. A day of a change of the clock has 23 or 25 hours.
class Car::DayTimeline::Clock
  # The start and the end of the day stay the same, so a render that asks
  # some hundred times builds them once
  def initialize(timeframe)
    @beginning = timeframe.beginning
    @ending = timeframe.beginning_of_next
  end

  attr_reader :beginning, :ending

  # Whether a time is the start of the day, or before it
  def starts_before?(time) = time <= beginning

  # Whether a time is the end of the day, or after it
  def ends_after?(time) = time >= ending

  # A time of the day in the time zone of the page. The end of the day is
  # 24:00, and not 00:00 of the next day.
  def at(time) = ends_after?(time) ? '24:00' : time.in_time_zone.strftime('%H:%M')

  # From one time to another, with a narrow space beside the dash that does
  # not break the line
  def range(from, to) = "#{at(from)}\u202F–\u202F#{at(to)}"
end
