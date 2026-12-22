# What the car did for a time of the day (see Car::DayTimeline::Component).
# The `kind` is :drive, :charge or :plugged. The chart draws it as a bar from
# `from` to `to`. An `estimated` time makes the bar paler. The
# `badge` stands above the bar: { amount:, unit:, detail: }, like the distance
# of a drive. `pauses` are the [from, to] within a charge in which the car did
# not charge.
#
# Its tooltip has a title, `lines` below it, like the town and the street of
# an address, `parts` ([[label, value], ...]) and `notes`. A drive to a place
# without an address has a `goal`: { url:, lines: }, where the tooltip asks for
# the name of the place, and the lines that then replace its own. An event with
# `href` opens its entry, on a phone at `sheet_href`.
Car::DayTimeline::Event = Data.define(:kind, :from, :to, :pauses, :title, :lines, :parts, :notes, :badge, :estimated, :goal, :href, :sheet_href) do
  def initialize(pauses: [], lines: [], parts: [], notes: [], badge: nil, estimated: false, goal: nil, href: nil, sheet_href: nil, **) = super # rubocop:disable Metrics/ParameterLists

  # The text of the tooltip for a screen reader
  def label = [title, *lines, *parts.map { it.join(' ') }, *notes].join(', ')

  # The event for the chart, without the links, which stand in the page
  def chart_data
    to_h.except(:href, :sheet_href).merge(from: ms(from), to: ms(to), pauses: pauses.map { |span| span.map { ms(it) } }).compact
  end

  private

  def ms(time) = time.to_i * 1000
end
