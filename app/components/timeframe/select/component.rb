class Timeframe::Select::Component < ViewComponent::Base
  # The name of a field: a caption above it on a phone, as the headings of
  # the groups below, and a label before it on a wide screen
  LABEL_CLASSES =
    'ui-caption ' \
    'lg:landscape:text-callout lg:landscape:normal-case lg:landscape:tracking-normal ' \
    'lg:landscape:text-fg-secondary'.freeze

  # A field with its name, as a tile on a phone (see the template)
  TILE_CLASSES = 'flex flex-col gap-1 min-w-0 lg:landscape:contents'.freeze

  # Shared CSS classes for form elements
  BACK_BUTTON_CLASSES = 'absolute left-4 top-1/2 -translate-y-1/2 flex items-center gap-2 text-fg-secondary hover:bg-fill rounded-control px-3 py-1.5 focus-ring cursor-pointer transition-colors text-caption font-medium tracking-wide uppercase'.freeze

  # The colors of a button of the select, with its period selected or not
  SELECTED_COLORS = 'bg-accent text-on-accent hover:bg-accent-strong'.freeze
  UNSELECTED_COLORS = 'bg-fill text-fg hover:bg-selected'.freeze

  public_constant :LABEL_CLASSES, :TILE_CLASSES, :BACK_BUTTON_CLASSES, :SELECTED_COLORS, :UNSELECTED_COLORS

  # The kinds of timeframes that the select can offer: a picker for a day, a
  # week, a month, a year or a range, and a group of the relative picker (see
  # Timeframe::Select::RelativePicker::Component)
  KINDS = %i[day week month year range hours days months all].freeze
  public_constant :KINDS

  # `page` gives the address of the selected timeframe and tells which kinds
  # and whether the forecast the page offers (see TimeframePage::Sensor).
  # `comparisons` are the links to the comparisons of the years, if any.
  # `forecast` says that the select belongs to the forecast, which none of
  # the fields can mark.
  def initialize(timeframe:, page:, comparisons: nil, forecast: false)
    super()
    @timeframe = timeframe
    @page = page
    @comparisons = comparisons
    @forecast = forecast
  end

  attr_reader :timeframe, :comparisons

  # The forecast, after the fields, as the arrow of today leads to it
  def forecast_items
    return [] unless @page.forecast?

    [{ name: t('.next_days'), href: helpers.forecast_path, current: @forecast }]
  end

  # The forecast looks like the period of a field
  def forecast_classes(item)
    [
      'flex items-center px-3 py-2 max-lg:py-3 rounded-control text-callout max-lg:text-subhead max-lg:leading-6 cursor-pointer transition-colors focus-ring',
      item[:current] ? SELECTED_COLORS : UNSELECTED_COLORS,
    ]
  end

  delegate :url_template, :offers?, to: :@page

  # The groups of the relative picker that the page offers
  def relative_groups = Timeframe::Select::RelativePicker::Component::GROUPS.select { offers?(it) }

  def min_date
    Rails.application.config.x.installation_date
  end
end
