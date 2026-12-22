# The data of the chart of a car on the timeline of a day (see
# Car::DayTimeline::Component and its component_controller.ts). All times are
# milliseconds.
module Car::DayTimeline::ChartData
  # `charging` and `driving` are the titles of the two lanes. The guest has no
  # drives.
  def chart_data(lane)
    {
      from: ms(clock.beginning),
      to: ms(clock.ending),
      today: timeline.timeframe.today?,
      zone: Time.zone.name,
      charging: t('.charge'),
      driving: (t('.drive') if lane.driving?),
      socLabel: t('.soc'),
      soc: (soc_points(soc_curve(lane)) if lane.soc?),
      socReadings: (soc_points(lane.soc_line) if lane.soc?),
      events: events(lane).map(&:chart_data),
    }.compact
  end

  private

  # The [time, percent, known] of a line of the state of charge: the drawn one
  # (see Car::DayTimeline::SocCurve), or the one of the readings for the
  # tooltip. `known` is 0 where the line from the point to the next one is an
  # estimate.
  def soc_points(line)
    last = line.last
    [*line.map { [ms(it.from), it.from_value.to_f.round(1), it.known ? 1 : 0] }, [ms(last.to), last.to_value.to_f.round(1), 1]]
  end

  def ms(time) = (time.to_f * 1000).round
end
