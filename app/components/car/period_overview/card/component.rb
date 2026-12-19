# Charging or driving in the car overview. Each figure loads its chart
# or opens its page (see Car::FigureTag). The tooltip points to its content.
#
# Both sizes show the cost beside the total. A phone keeps the rates and
# the energy of each source in the sheet of the total.
class Car::PeriodOverview::Card::Component < ViewComponent::Base
  include Car::FigureTag

  # A figure with the label above its value, like the cost or a rate per
  # 100 km
  Cell = Data.define(:figure, :label)
  public_constant :Cell

  # The link to the list of the card. `notes` name the open tasks of the
  # list, like the sessions to review. The link has an amber dot then, and a
  # screen reader reads the notes. A list with `sheet_href` opens in a sheet
  # on a phone (see SheetPage). A link with `phone_only` stands in the place
  # of something that a phone leaves out, like the savings in the place of
  # their bar.
  List = Data.define(:label, :href, :notes, :sheet_href, :phone_only) do
    def initialize(notes: [], sheet_href: nil, phone_only: false, **) = super
  end
  public_constant :List

  # A period without a value, like a day without charging: a crossed out
  # icon and a text. `add` is a button for a new entry below them, a hash
  # with :href, :sheet_href for a phone and :label.
  Empty = Data.define(:icon, :text, :add) do
    def initialize(add: nil, **) = super
  end
  public_constant :Empty

  # `icon` stands before the title on a wider screen. `main` is the total,
  # whose tooltip adds what the card does not show. `sheet` is the figure
  # whose tooltip is the sheet of a phone: the total with all that the card
  # leaves out on a phone. `cost` is a Cell beside the total, `rates` are
  # Cells below it, `lists` are Lists. Without a value, show the empty state
  # alone unless a list still has entries to review. Only charging has a
  # `bar`: a Car::Figure with a Ui::ShareBar as its value, in whose place
  # the empty state stands.
  def initialize(title:, icon:, timeframe:, main:, sheet:, cost:, rates: [], lists: [], bar: nil, empty: nil) # rubocop:disable Metrics/ParameterLists
    super()
    @title = title
    @title_icon = icon
    @timeframe = timeframe
    @main = main
    @sheet = sheet
    @cost = cost
    @rates = rates
    @lists = lists
    @bar = bar
    @empty = empty
  end

  attr_reader :title, :title_icon, :timeframe, :main, :sheet, :cost, :rates, :lists, :bar, :empty

  # The bar, or its place without a value
  def bar? = !bar.nil?

  # Whether the card shows `empty` alone
  def empty_only? = empty.present? && lists.none?

  # The box of a card, which its placeholder shares while the figures load:
  # the ground of a tile, like the figures of the heat pump. On a wider
  # screen, each card starts from its least height, which holds its content.
  BOX = 'min-h-0 flex-1 rounded-tile bg-tile lg:min-h-52 lg:basis-52 lg:rounded-card'.freeze
  public_constant :BOX

  # The room left over goes to the cards by their rows of figures, so each
  # row has the same space: the driving with its rates gets two parts.
  def self.grow_class(rows) = ('lg:grow-2' if rows > 1)

  def grow_class = self.class.grow_class(rates.any? && !empty_only? ? 2 : 1)

  # The grid of the card. On a wider screen, the total and the bar stand
  # together in the middle of the room below the title, and the rates take
  # half of the room.
  def layout_class
    return 'flex' if empty_only?

    ['grid grid-cols-2 grid-rows-[1fr_auto_auto] px-2 lg:px-4 lg:py-2', bar? ? 'lg:grid-rows-[auto_1fr_auto_auto_1fr]' : 'lg:grid-rows-[auto_1fr_1fr]']
  end

  def total_cell = @total_cell ||= Cell.new(figure: main, label: t("sensors.#{main.sensor_name}"))

  LARGE = 'text-3xl xl:text-4xl [&_.sensor-value-unit]:text-[0.65em]'.freeze
  SMALL = 'text-2xl xl:text-3xl [&_.sensor-value-unit]:text-[0.7em]'.freeze
  VALUE = 'font-medium tabular-nums whitespace-nowrap [&_.sensor-value-unit]:font-normal [&_.sensor-value-unit]:opacity-80'.freeze
  private_constant :LARGE, :SMALL, :VALUE

  # The figures of a wider screen with the classes of their place in the
  # grid and their size: the total and the cost on top, the rates below
  def wide_figures
    top = bar? ? 'row-start-3' : 'row-start-2'
    [
      [total_cell, ['col-start-1', top, LARGE]],
      [cost, ['col-start-2', top, LARGE]],
      *rates.map { [it, ['row-start-3 border-t border-faint/60', SMALL]] },
    ]
  end

  # The links to the lists are gray, so the figures stay in front: on a phone
  # each one fills its part of the row at the foot of the card, on a wider
  # screen it stands beside the title.
  PHONE_LINK_CLASS = 'flex flex-1 items-center justify-center px-1 text-callout font-medium text-fg-secondary focus-ring active:opacity-70'.freeze
  WIDE_LINK_CLASS = ['col-start-2 row-start-1 self-center justify-self-end', *Ui::Button::Component.classes(style: :quiet)].compact.freeze
  private_constant :PHONE_LINK_CLASS, :WIDE_LINK_CLASS
end
