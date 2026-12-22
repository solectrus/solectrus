# The charging of a period as a card of the overview of the car page (see
# Car::PeriodOverview::Component): the charged energy, below it a bar of the
# sources, and the energy cost. The tooltip of the bar has the energy and
# the share of each source, the tooltip of the cost the cost of each source.
# Energy without a grid share, like without the power splitter, shows as the
# wallbox alone beside them. The numbers are the charging
# sessions of the selected cars (see Car::Report).
#
# The link to the sessions names the sessions that the numbers leave out: on
# "all" the wallbox sessions that are not assigned, which count for no car,
# and for the admin the proposals of the offsite sessions. Without them the
# numbers would be too small without a reason.
class Car::PeriodOverview::Charging::Component < ViewComponent::Base
  include Car::ChartLink

  # `all` is whether the page shows "all" and not one selected car.
  # `timeline` is the Car::DayTimeline of a day.
  def initialize(report:, all: false, timeline: nil)
    super()
    @report = report
    @all = all
    @timeline = timeline
  end

  attr_reader :report

  delegate :timeframe, to: :report

  def total_kwh = report.sessions.kwh

  # An energy below 1 kWh shows in Wh, so a small source does not round to
  # "0 kWh" beside a share above 0
  def energy_value(kwh, precision: total_kwh >= 100 ? 0 : 1)
    scaling = kwh.positive? && kwh < 1 ? :auto : :kilo
    Sensor::Value::Component.new(kwh * 1000, :wallbox_power, context: :total, scaling:, precision:)
  end

  # The sources with energy in the order of the bar, PV first. Without
  # charged energy there is none.
  def sources
    @sources ||= total_kwh.positive? ? report.sources.select { it.kwh.positive? } : []
  end

  # The charged energy of a wider screen. The bar names the sources, and the
  # cost has a figure of its own, so it has no tooltip.
  def energy_figure = Car::Figure.new(sensor_name: :car_charging, value: energy)

  # The sheet of a phone, which has no bar and no figures beside the total:
  # the energy and the share of each source, the charged energy and the
  # cost, each with a link to its chart.
  def sheet_figure
    cost = plain_cost_figure
    parts = [
      Car::Tooltip::Component::Part.new(label: t('sensors.car_charging'), value: energy, href: chart_href(:car_charging)),
      *energy_parts,
      (Car::Tooltip::Component::Part.new(label: t('sensors.car_charging_costs'), value: cost.value, href: chart_href(:car_charging_costs)) if report.sessions.cost?),
      *cost.parts,
    ].compact
    Car::Figure.new(sensor_name: :car_charging, value: energy, title: t('car_breakdown.charging'), parts:, notes: cost.notes)
  end

  # The bar of the sources, which loads the chart of the charged energy. Its
  # tooltip has the energy and the share of each source, and a screen reader
  # reads the label of each source with its share
  def bar
    segments = sources.map { Ui::ShareBar::Component::Segment.new(value: it.kwh, css: Car::ChargingSource[it.key].color_class) }
    label = energy_parts.map { "#{it.label} #{it.percent} %" }.join(', ')
    Car::Figure.new(sensor_name: :car_charging, value: Ui::ShareBar::Component.new(size: :thin, segments:, label:), title: t('sensors.car_charging'), parts: energy_parts)
  end

  # The cost beside the charged energy
  def cost_cell = Car::PeriodOverview::Card::Component::Cell.new(figure: cost_figure, label: t('.cost'))

  # The cost, which the title of its tooltip names, with its summands: each one
  # after the first with its sign, and the cost with an equals sign below them.
  # The cost of the guest is a part of the cost, so it has neither.
  def cost_figure
    figure = plain_cost_figure
    return figure unless report.sessions.cost?
    return figure if summands.one? && !guest_cost

    parts =
      summands.zip(rounded_cost.parts).map.with_index do |(summand, value), index|
        Car::Tooltip::Component::Part.new(label: summand.label, value: index.zero? ? currency(value) : signed_currency(value), color: summand.color)
      end
    parts << Car::Tooltip::Component::Part.new(label: t('.total'), value: safe_join(['= ', cost_value(rounded_cost.sum, sign: :neutral, minus: true, **rounded_cost.options)])) if summands.many?
    figure.with(parts: [*parts, *figure.parts])
  end

  # The link to the list of the sessions, with the sessions that the numbers
  # leave out (see ChargingSession::Review). It opens the list of all
  # sessions, which offers them alone. A period without charging and without
  # such sessions has none.
  def list
    return @list if defined?(@list)

    notes = review_notes
    return @list = nil if sources.none? && notes.none?

    @list = Car::PeriodOverview::Card::Component::List.new(label: t('charging_sessions.title'), href: sessions_path, sheet_href: sessions_path(sheet: 1), notes:)
  end

  # A period without charging says so. Sessions that the numbers leave out
  # keep the figures with 0, beside the link that names them (see
  # Car::PeriodOverview::Card::Component#empty_only?).
  def empty = (Car::PeriodOverview::Card::Component::Empty.new(icon: 'charging-station', text: t('.none'), add:) if sources.none?)

  # The admin adds a charge that no detection found, but not on a day whose
  # readings rule out a charge
  def add
    return if !helpers.admin? || @timeline&.charge_ruled_out?

    {
      href: helpers.new_cars_charging_session_path(return_to: sessions_path('offsite')),
      sheet_href: helpers.new_cars_charging_session_path(sheet: 1, return_to: sessions_path('offsite', sheet: 1)),
      label: t('charging_sessions.new'),
    }
  end

  # The note of the sessions to review of each kind that has some
  def review_notes
    [
      (t('car_breakdown.unassigned', count: unassigned_count) if unassigned_count.positive?),
      (t('car_breakdown.unconfirmed', count: proposal_count) if proposal_count.positive?),
    ].compact
  end

  # The list of all sessions, or of a kind, in the timeframe and with the car
  # of the page
  def sessions_path(kind = nil, **)
    helpers.cars_charging_sessions_path(kind:, timeframe: timeframe.to_param, car: helpers.selection_params[:car], **)
  end

  private

  def energy = @energy ||= render(energy_value(total_kwh))

  def energy_parts = @energy_parts ||= sources.map { energy_part(it) }

  # The cost of a source by what it is, beside the color of the source: the
  # grid costs of the grid and the lost feed-in revenue of PV. An offsite
  # session and the wallbox without a grid share have one price for
  # everything, so their cost has the name of the source.
  COST_LABEL_KEYS = { pv: 'sensors.opportunity_costs', grid: 'sensors.grid_costs' }.freeze
  private_constant :COST_LABEL_KEYS

  def cost_label_key(key) = COST_LABEL_KEYS.fetch(key) { Car::ChargingSource[key].label_key }

  # The whole share of the source, rounded so the shares add up to 100
  def share_of(key)
    @shares ||= sources.map(&:key).zip(LargestRemainder.round(sources.map { it.kwh * 100 / total_kwh })).to_h
    @shares.fetch(key, 0)
  end

  # Sessions without a price have no cost, so their sum of 0 is no number. The
  # tooltip has the cost of the guest, which the cost of "all" holds, and why
  # the cost is a minimum.
  def plain_cost_figure
    @plain_cost_figure ||= begin
      sessions = report.sessions
      parts = guest_cost ? [Car::Tooltip::Component::Part.new(label: t('.guest'), value: currency(guest_cost))] : []
      Car::Figure.new(sensor_name: :car_charging_costs, title: t('.cost_title'), value: sessions.cost? ? cost_value(sessions.cost) : '–', parts:, notes: cost_notes(sessions))
    end
  end

  # A cost without the cost of each session is a minimum with a sign
  def cost_value(cost, **) = safe_join([('≥ ' unless report.sessions.costed?), render(Sensor::Value::Component.new(cost, :total_costs, **))])

  # Why the cost is a minimum
  def cost_notes(sessions) = [(t('charging_sessions.cost_incomplete') if sessions.cost? && !sessions.costed?)].compact

  # A part of the cost in the color of its source
  Summand = Data.define(:key, :label, :amount) do
    def color = Car::ChargingSource[key].color
  end
  private_constant :Summand

  # The cost of each source, also one without energy. With a bonus of the
  # supplier, the cost of the grid splits into the energy costs of the tariff and
  # the bonus, as in SplittedCosts::Component. So does the cost of the wallbox, for the sessions
  # without a grid share (see ChargingSession::Cost).
  def summands
    @summands ||=
      report.sources.select(&:counts?).flat_map do |source|
        key = source.key
        bonus = report.bonus.fetch(key, 0.0)
        next Summand.new(key:, label: t(cost_label_key(key)), amount: source.cost) if bonus.round(2).zero?

        [
          Summand.new(key:, label: t('sensors.grid_energy_costs_short'), amount: source.cost + bonus),
          Summand.new(key:, label: t('sensors.grid_bonus_short'), amount: -bonus),
        ]
      end
  end

  # The summands, rounded to add up to the cost as shown. The cost of the grid
  # takes the rest, or the one of the wallbox without it.
  def rounded_cost
    @rounded_cost ||= RoundedSum.new(summands.map(&:amount), rest: summands.index { it.key.in?(%i[grid wallbox]) }, unit: :money)
  end

  def energy_part(source)
    style = Car::ChargingSource[source.key]
    Car::Tooltip::Component::Part.new(label: t(style.label_key), value: render(energy_value(source.kwh)), color: style.color, percent: share_of(source.key))
  end

  # The cost of the guest sessions, which "all" holds, or nil
  def guest_cost
    return unless @all

    guest = report.guest_sessions
    guest.cost if guest.cost? && guest.cost.positive?
  end

  def currency(value) = Sensor::ValueFormatter.new(value, unit: :money, **rounded_cost.options).to_s

  def signed_currency(value) = "#{value.negative? ? '−' : '+'} #{currency(value.abs)}"

  # The wallbox sessions that are not assigned. "all" names them, because its
  # numbers leave them out. They can be the charge of any car or of the guest,
  # so each selection names them for the admin.
  def unassigned_count = @all || helpers.admin? ? report.unassigned_sessions.count : 0

  # The proposals, which only the admin sees
  def proposal_count = helpers.admin? ? report.proposal_count : 0
end
