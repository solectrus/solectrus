# The filter of the list of the charging sessions in one button: the car and
# the place of the charge, each a group of the menu, like the options of the
# top 10 (see Top10::Options::Component). It stands in the head of the list,
# at the left on the desktop and in the middle on a phone. The button names
# the car and the place. A phone names only what narrows the list, or says
# that it shows all sessions. The menu marks the current choice of each group.
class ChargingSession::Filter::Component < ViewComponent::Base
  # `selection` is the car of the page (see CarSelection). `kinds` are the
  # kinds that the list offers, and `kind` is the one it shows, nil for
  # each kind. `car_path` and `kind_path` give the address of a choice, also
  # of nil. `review_counts` has the number of the sessions to review of each
  # kind. A dot marks a kind with some, so each list shows it. The guest
  # charges at the wallbox alone, so the kind is fixed then.
  #
  # With `replace`, a choice replaces the entry of the browser history, so
  # the way back leaves the list. The sheet of a phone has no address of its
  # own, so it goes without.
  def initialize(selection:, kinds:, kind:, review_counts:, car_path:, kind_path:, replace: true) # rubocop:disable Metrics/ParameterLists
    super()
    @selection = selection
    @kinds = kinds
    @kind = kind
    @review_counts = review_counts
    @car_path = car_path
    @kind_path = kind_path
    @replace = replace
  end

  # With one car, no guest and one kind, there is nothing to choose
  def render? = cars? || kinds?

  def call
    render Ui::Dropdown::Component.new(
      name: 'charging-sessions-filter',
      items: groups,
      display_name: safe_join([helpers.icon('filter', class: 'fa-fw'), tag.span(text, class: 'max-lg:hidden'), tag.span(short_text, class: 'lg:hidden')]),
      choices: true,
      stacked: true,
      label: "#{t('.label')}: #{text}",
      look: :pill,
      menu_position: :left,
    )
  end

  # The current choice of each group
  def text = join(current_items)

  # The choices that narrow the list
  def short_text = join(current_items.select { it.id.present? }).presence || t('.all')

  private

  def groups = @groups ||= [(car_group if cars?), (kind_group if kinds?)].compact

  def current_items = groups.filter_map { |group| group[:items].find(&:current) }

  def join(items) = items.map { it.short_name.presence || it.name }.join(' · ')

  def cars? = @selection.offered.many? || @selection.guest_offered?

  def kinds? = @kinds.many?

  def car_group
    {
      name: t('.car'),
      items: Car::Select::Component.menu_items(
        helpers,
        cars: @selection.offered,
        selected: @selection.to_param.to_s,
        path: @car_path,
        guest: @selection.guest_offered?,
        data:,
      ),
    }
  end

  def kind_group = { name: t('.kind'), items: [nil, *@kinds].map { kind_item(it) } }

  def kind_item(kind)
    fixed = @selection.guest?

    Ui::MenuItem::Component.new(
      name: t("car_breakdown.#{kind || 'all'}_short"),
      href: (@kind_path.call(kind) unless fixed),
      id: kind.to_s,
      current: kind == @kind,
      disabled: fixed,
      dot: (review_note(kind) unless fixed),
      leading: helpers.icon(ChargingSession::List::Component::KIND_ICONS[kind], class: 'shrink-0 w-[1.25em] opacity-60'),
      data:,
    )
  end

  # Like "1 unconfirmed"
  def review_note(kind)
    count = @review_counts[kind].to_i
    t("charging_sessions.open.#{kind}", count:) if count.positive?
  end

  def data = @replace ? { turbo_action: 'replace' } : {}
end
