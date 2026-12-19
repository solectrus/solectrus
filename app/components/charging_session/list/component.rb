# The list of the charging sessions, a page below the car page: a head with
# the filter, the sums of the list and, for the admin, the button of the map
# of the offsite sessions and the button for a new session. Below, a table on
# the desktop and a grouped list on a phone, grouped by week or month (see
# Timeframe::RowGroups), and a next page that loads when it comes into view.
#
# The sums are the sessions that count, like the chart above. The admin also
# sees the sessions to review in the list, which the sums leave out (see
# ChargingSession::Review). An amber link beside the sums names their number
# and shows them alone, with a sentence about what to do with them. It is an
# amber button with an x then, which shows each session again.
class ChargingSession::List::Component < ViewComponent::Base
  # The switch of the sessions to review: their number, whether the list
  # shows them alone, and the list the other way
  ReviewSwitch = Data.define(:number, :on, :href)
  public_constant :ReviewSwitch

  # The icon of all sessions (nil) and of each kind, in the filter and in an
  # empty list
  KIND_ICONS = { nil => 'layer-group', 'wallbox' => 'house', 'offsite' => 'charging-station' }.freeze
  public_constant :KIND_ICONS

  # `kind` is the kind of the sessions, nil for a list of each kind.
  # `selection` is the car of the page (see CarSelection). `filter` is the
  # filter of the car and the kind (see ChargingSession::Filter::Component).
  # `map_path` opens the map of the sessions, or is nil. `review` is the
  # switch of the sessions to review, or nil. `add` is the button of the
  # desktop for a new session, a hash with :href and :label, or nil. `mixed`
  # and `show_car`: see ChargingSession::Row::Component. In the `sheet` of a
  # phone, the head of the sheet has the button of the map.
  def initialize(charging_sessions:, kind:, selection:, filter:, add:, mixed:, show_car:, pagy: nil, timeframe: nil, map_path: nil, review: nil, sheet: false) # rubocop:disable Metrics/ParameterLists
    super()
    @charging_sessions = charging_sessions
    @kind = kind
    @selection = selection
    @pagy = pagy
    @timeframe = timeframe
    @filter = filter
    @map_path = map_path
    @review = review
    @add = add
    @mixed = mixed
    @show_car = show_car
    @sheet = sheet
  end

  attr_reader :charging_sessions, :kind, :pagy, :timeframe, :filter, :review, :add, :mixed, :show_car, :sheet

  # The kind in the keys of the texts
  def kind_key = kind || 'all'

  # The map shows the sessions that count, like the sums, so a list of
  # proposals alone has nothing to show on it
  def map_path = (@map_path if totals.any?)

  def map_label = t('.map')

  def review_only? = review&.on

  # A visitor sees no session of the days that only the admin sees (see
  # Car::AdminOnlyDays), also not in the sums. A note says so whenever the
  # list holds such a day, also without a session there, so the note itself
  # tells nothing.
  def public_only? = !helpers.admin?

  def admin_only_note? = public_only? && (timeframe.nil? || Car::AdminOnlyDays.overlap?(timeframe))

  def sessions
    @sessions ||= charging_sessions.to_a
  end

  # The Sums of the sessions that count, of the whole list and not only of
  # its first page. The sums count each charge once, so they take the
  # sessions and not the joined charges, whose columns lack the tiers.
  def totals
    @totals ||= ChargingSession.listed(kind, timeframe:, filter: @selection.filter, public_only: public_only?).sums
  end

  # The sums in one line: the sessions, the energy and the cost. They stay
  # while the list shows the sessions to review alone, whose switch names
  # their number, so the head keeps its layout. Without a session that
  # counts, like a list of proposals alone, the sums would be 0, and an
  # empty list says so below.
  def totals_text
    return if totals.none?

    parts = [
      "#{totals.count} #{t('charging_sessions.count', count: totals.count)}",
      Sensor::ValueFormatter.new(totals.kwh * 1000, unit: Sensor::Registry[:wallbox_power].unit, context: :total, scaling: :kilo).to_s,
      (cost_text if totals.cost?),
    ]
    parts.compact.join(' · ')
  end

  # A cost without the cost of each session is a minimum, which the sums
  # explain
  def totals_note = (t('charging_sessions.cost_incomplete') if totals.any? && totals.cost? && !totals.costed?)

  # The sums as the columns of a phone, each value with its caption. The
  # cost has the note of a minimum in its tooltip.
  def stats
    return [] if totals.none?

    [
      Car::ListBox::Component::Stat.new(value: helpers.number_with_delimiter(totals.count), caption: t('.count', count: totals.count)),
      Car::ListBox::Component::Stat.new(value: render(Sensor::Value::Component.new(totals.kwh * 1000, :wallbox_power, context: :total, scaling: :kilo)), caption: t('.charged')),
      (Car::ListBox::Component::Stat.new(value: cost_value, caption: t('.cost'), note: totals_note) if totals.cost?),
    ].compact
  end

  # An empty list names the guest or the kind in its title, and the car of
  # the page below it
  def empty_title = t(@selection.guest? ? 'charging_sessions.empty.guest' : "charging_sessions.empty.#{kind_key}")

  def empty_text
    car = @selection.car
    safe_join([car_icon(car.display_color, class: 'mr-1.5'), car.display_name]) if car
  end

  # The list of the proposals alone dismisses them at once, for a time
  # without receipts (see #6021). The list of each kind does not, because it
  # also holds sessions that are no proposals.
  def dismiss_all? = review_only? && kind == 'offsite' && review.number.positive?

  # The text of the switch of the sessions to review, like "3 unconfirmed",
  # with the number in bold, like the sums beside it
  def review_label
    text = t("charging_sessions.open.#{kind_key}", count: review.number)
    number = review.number.to_s
    safe_join([tag.span(number, class: 'font-bold'), text.delete_prefix(number)])
  end

  REVIEW_CLASS = 'inline-flex items-center gap-1.5 h-7 rounded-full text-callout lg:text-body whitespace-nowrap tabular-nums focus-ring click-animation'.freeze
  REVIEW_OFF_CLASS = 'px-1 text-attention-strong hover:underline underline-offset-4'.freeze
  REVIEW_ON_CLASS = 'px-2.5 bg-attention text-on-attention hover:brightness-110'.freeze
  private_constant :REVIEW_CLASS, :REVIEW_OFF_CLASS, :REVIEW_ON_CLASS

  # The columns of the table from lg up: the day, the time, the energy, the
  # state of charge, the place or the PV share, and the cost. The ring of a
  # mixed list comes first, the car follows the time.
  GRID_COLUMNS = {
    6 => 'lg:grid-cols-[auto_auto_auto_auto_minmax(0,1fr)_auto]',
    7 => 'lg:grid-cols-[auto_auto_auto_auto_auto_minmax(0,1fr)_auto]',
    8 => 'lg:grid-cols-[auto_auto_auto_auto_auto_auto_minmax(0,1fr)_auto]',
  }.freeze
  private_constant :GRID_COLUMNS

  def grid_columns = GRID_COLUMNS[[mixed, show_car].count(true) + 6]

  private

  # A wallbox session has no cost on a day without a price, so the total
  # cost is a minimum
  def cost_text
    cost = number_to_currency(totals.cost, unit: Currency.symbol)
    totals.costed? ? cost : "≥ #{cost}"
  end

  # Cents below 100, where they still count, whole amounts above, so the
  # column keeps its width
  def cost_value
    precision = totals.cost >= 100 ? 0 : 2
    safe_join([('≥ ' unless totals.costed?), render(Sensor::Value::Component.new(totals.cost, :total_costs, precision:))])
  end
end
