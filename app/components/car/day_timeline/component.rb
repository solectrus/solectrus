# The day of the selected cars (see Car::DayTimeline), beside the figures of
# a day on the car page. Each car has a chart of its own (see
# component_controller.ts): its drives and its charges as thin bars, and
# below them the line of its state of charge. The tooltip tells for each
# time what the car did (see Car::DayTimeline::Event).
#
# The running day ends at now: the rest of the day stays empty and lies in a
# faint shade.
class Car::DayTimeline::Component < ViewComponent::Base
  include Car::DayTimeline::ChargeEvents
  include Car::DayTimeline::DriveEvents
  include Car::DayTimeline::ChartData
  include Car::DayTimeline::SocCurve

  CONTROLLER = 'car--day-timeline--component'.freeze
  private_constant :CONTROLLER

  # The zoom button stands in the row of the title above the chart: up by
  # its height and the gap of the section
  ZOOM_CLASS = 'min-h-0 flex-1 [--zoom-top:-2.5rem] lg:[--zoom-top:-2.75rem]'.freeze
  private_constant :ZOOM_CLASS

  # From empty to full in quarters. The tooltip shows the nearest one.
  SOC_ICONS = %w[battery-empty battery-quarter battery-half battery-three-quarters battery-full].freeze
  public_constant :SOC_ICONS

  # `named` names the car also on a single timeline, for "all" on a page that
  # offers a select: the select names no car then. The timeline stands beside
  # the cards of the day (see Car::PeriodOverview::Component), in the place
  # of the chart of a period. `car` names the placeholder, whose timeline is
  # not there yet.
  def initialize(timeline:, named: false, car: nil)
    super()
    @timeline = timeline
    @named = named
    @car = car
  end

  attr_reader :timeline

  delegate :lanes, to: :timeline

  # The box while the timeline loads, in its height. The first timeline is
  # that of the first car, so a named placeholder has its title already, and
  # the chart does not move when the timeline comes.
  def self.placeholder(named: false, car: nil) = new(timeline: nil, named:, car:)

  def placeholder? = timeline.nil?

  # Whether the title of a timeline is the name of its car or the guest:
  # several timelines and "all" need it, a single car does not
  def named_lanes? = @named || (!placeholder? && lanes.many?)

  def lane_title(lane) = named_lanes? ? lane_name(lane) : t('.title')

  def lane_name(lane)
    if lane.nil? then @car&.display_name
    elsif lane.guest? then t('.guest')
    else lane.car.display_name
    end
  end

  # A single timeline fills the height of the cards, and on a phone the rest
  # of the window. Several timelines keep their heights on a phone, and the
  # window scrolls. On the desktop, each car grows into the height of the
  # cards.
  def fills? = placeholder? || lanes.one?

  # Without a lane, the class of the box around all timelines
  def fill_class(lane = nil)
    if fills?
      'flex-1'
    elsif lane ? !lane.guest? : !lanes.all?(&:guest?)
      'lg:flex-1'
    end
  end

  # At least a height in which the line stays legible, so a small phone
  # scrolls. Without a state of charge, only the thin lanes are there, and a
  # car has a tile below them that says so in the place of the line.
  def chart_height_class(lane)
    if lane && !lane.soc? then lane.driving? ? 'h-44' : 'h-30'
    elsif fills? then 'min-h-80 flex-1'
    else 'h-80 lg:h-auto lg:min-h-80 lg:flex-1'
    end
  end

  # The morph of a refresh leaves the canvas alone, and the controller draws
  # the new data
  def chart_data_attributes
    { controller: CONTROLLER, action: "turbo:before-morph-element->#{CONTROLLER}#keepCanvas turbo:morph-element->#{CONTROLLER}#refresh" }
  end

  def target(name) = { "#{CONTROLLER}-target": name }

  # The link of an event, which a click on its bar follows too. Its tooltip
  # shows while the link has the focus.
  def event_link(event, index, href, css_class)
    link_to(event.label, href, class: css_class, data: Ui::TurboModal::Component.link_data(**target('link'), event: index, action: "focus->#{CONTROLLER}#focusLink blur->#{CONTROLLER}#leave"))
  end

  # The events in the order of time. Each call has the same order, because
  # the chart finds the link of an event by its index.
  def events(lane)
    @events ||= {}.compare_by_identity
    @events[lane] ||= [*plugged_events(lane), *charge_events(lane), *drive_events(lane)].sort_by.with_index { |event, index| [event.from, index] }
  end

  def chart_label(lane)
    return t('.title') unless lane.soc?

    t('.soc_label', from: lane.soc_line.first.from_value.round, to: lane.soc_line.last.to_value.round)
  end

  private

  def clock = @clock ||= Car::DayTimeline::Clock.new(timeline.timeframe)

  # The time of an event, the first line below its title: from its start to
  # its end, since its start without an end, like where it runs on, or until
  # its end without a start, like where it is not known. Without both, the
  # event has no time. The note of an estimated time tells it (see
  # #charge_notes).
  def time_text(from, to)
    if from && to then clock.range(from, to)
    elsif from then t('.since', from: clock.at(from))
    elsif to then t('.until', to: clock.at(to))
    end
  end

  def soc_part(from, to)
    [t('.soc'), t('.soc_change', from: from.round, to: to.round)] if from && to
  end
end
