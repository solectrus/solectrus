# The tokens that the foundations of the design system show in Lookbook
# (FoundationsPreview), with their roles. The values live in
# app/frontend/stylesheets/tokens.css and
# app/frontend/stylesheets/sensor_colors.css.
module FoundationTokens
  # Grounds: name => role
  GROUNDS = {
    'page' => 'The page of figures on a phone and the page card on the desktop',
    'canvas' => 'The gray page behind cards on a phone',
    'surface' => 'A card, a cell of a grouped list',
    'fill' => 'A pill, a chip, a round button on a card or a page',
    'tile' => 'The solid ground of a figure, a badge of the balance, a table',
    'segment-frame' => 'The frame around the segments of the balance, a step darker than a tile in light mode',
    'fill-strong' => 'The hover, press or selection of a fill or a row',
    'line' => 'A separator, a border, the empty part of a meter or of a switch that is off',
  }.freeze
  public_constant :GROUNDS

  # Text: name => role. Each shows its contrast on surface and canvas.
  TEXT = {
    'fg' => 'The main text',
    'fg-secondary' => 'A label, the title of an empty state',
    'muted' => 'The subtitle of a cell, a footer, a caption',
    'faint' => 'A dash without a value, a chevron. Not for text with meaning.',
    'link' => 'A text link',
  }.freeze
  public_constant :TEXT

  # Pairs of a text and its ground: [text, ground, role]
  PAIRS = [
    ['on-accent', 'accent', 'The primary button'],
    ['on-accent', 'accent-strong', 'The primary button on hover or press'],
    ['on-selected', 'selected', 'The current chip or menu entry'],
    ['fg', 'fill', 'A hint about something to review'],
    ['on-attention', 'attention', 'A badge for something to review'],
    ['on-banner', 'banner', 'The band at the top of the page'],
    ['signal-negative-strong', 'signal-negative-soft', 'A warning about a loss'],
    ['signal-positive-strong', 'signal-positive-soft', 'A gain, like the savings'],
    ['on-chrome', 'chrome', 'The title bar and the top navigation'],
    ['on-chrome', 'chrome-control', 'A round button on the chrome'],
    ['on-chrome', 'chrome-tab', 'The current tab of the tab bar on a phone'],
    ['on-danger', 'danger', 'A button that removes something'],
  ].freeze
  public_constant :PAIRS

  # Marks without a text on them: name => [role, the ground they stand on].
  # Each shows its contrast to that ground. The ring of the current chip is
  # left out: the fill and the text of the chip mark it, the ring only edges it.
  # A round button on the chrome is a ground for its icon (see PAIRS).
  MARKS = {
    'accent' => ['The fill of the primary button, the marker of today', 'surface'],
    'focus' => ['The ring of the keyboard focus', 'surface'],
    'attention-strong' => ['The dot of something to review', 'surface'],
    'on-chrome-positive' => ['The dot of the live status on the bar', 'chrome-control'],
    'on-chrome-warning' => ['The dot of a status that is not ok, on the bar', 'chrome-control'],
    'on-chrome-negative' => ['The dot of a missing status on the bar', 'chrome-control'],
  }.freeze
  public_constant :MARKS

  # Good, middle and bad values: text on surface
  SIGNALS = %w[signal-positive signal-warning signal-negative].freeze
  public_constant :SIGNALS

  # The colors of the sensors, the same in the balance, the charts and the
  # tooltips. The palette switch changes them.
  SENSORS = {
    'sensor-pv' => 'PV generation',
    'sensor-grid' => 'Grid import',
    'sensor-revenue' => 'Grid export',
    'sensor-battery' => 'Battery',
    'sensor-house' => 'House',
    'sensor-heatpump' => 'Heat pump',
    'sensor-wallbox' => 'Wallbox',
    'sensor-heatpump-env' => 'Heat from the environment',
    'sensor-heatpump-heating' => 'Heating energy',
    'sensor-heatpump-cop' => 'Coefficient of performance',
    'sensor-inverter-diff' => 'PV not reported by an inverter',
    'sensor-costs' => 'Costs',
    'sensor-savings' => 'Savings',
    'sensor-co2' => 'CO₂ saved',
    'sensor-autarky' => 'Autarky',
    'sensor-forecast-clearsky' => 'Clear-sky forecast',
    'sensor-car-consumption' => 'Car consumption',
    'sensor-car-cost-rate' => 'Car costs per 100 km',
    'sensor-car-range' => 'Car range',
    'sensor-consumer-other' => 'Other consumers',
  }.freeze
  public_constant :SENSORS

  # The type scale: class => [size and line height, role, sample]
  TYPE = {
    'text-title' => ['24/32, bold', 'The title of a page', 'Charging sessions'],
    'text-title-2' => ['20/28, semibold', 'The title of a section', 'Comparison with a combustion car'],
    'text-headline' => ['17', 'The name of a cell, the title of a sheet', 'Electricity price'],
    'text-body' => ['16/24', 'Running text', 'The heat pump covered 71 % of its energy from the PV system.'],
    'text-subhead' => ['15', 'Secondary text of a sheet', 'Since the last charge'],
    'text-callout' => ['14/20', 'A hint, a button, a detail', 'Each payment counts from its date on'],
    'text-footnote' => ['13/18', 'A note below a figure', 'Each day at the rate of the 14 days around it'],
    'text-micro' => ['11/16', 'The smallest label in a tight cell', 'vs. last year'],
    'text-caption' => ['12/16', 'A small text, and the label above a group in capitals (ui-caption)', 'Tariffs'],
  }.freeze
  public_constant :TYPE

  # The corners: class => role
  RADII = {
    'rounded-control' => 'A button, an input, a segment (8px)',
    'rounded-tile' => 'A tile, the icon of a cell (12px)',
    'rounded-card' => 'A card, a list, a sheet (16px)',
    'rounded-full' => 'A chip, a badge, a switch, a round button',
  }.freeze
  public_constant :RADII

  # The spacing steps the app uses: step => role
  SPACING = {
    '1' => 'Between an icon and a short label',
    '2' => 'Between chips, between icon and label of a button',
    '3' => 'Between the icon and the name of a cell',
    '4' => 'The side gutter of a phone, the padding of a card',
    '6' => 'The padding of a card from sm, between two groups',
    '8' => 'Between two sections of a page',
  }.freeze
  public_constant :SPACING
end
