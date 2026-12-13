# A bar of the parts of a whole, like PV and grid in a charge or the savings
# against a combustion car. Each part has its share of the width.
#
# `size` sets the height: `:thin` (4px, 8px on a wide screen) below a
# figure, `:small` (8px) for a row of a list, `:medium` (12px) for a tooltip
# or a card, `:large` (40px, 48px on a wide screen) with the labels inside
# the parts. A large bar stands beside the tiles, so its track has their
# ground. A label has its forms from long to short, and each part shows
# the longest form that fits (see component_controller.ts). Without parts,
# the bar is an empty track, like while the figures load.
#
#   = render Ui::ShareBar::Component.new(size: :small, label: '62 % PV', segments: [
#       Ui::ShareBar::Component::Segment.new(value: 62, css: 'bg-sensor-pv'),
#       Ui::ShareBar::Component::Segment.new(value: 38, css: 'bg-sensor-grid'),
#     ])
class Ui::ShareBar::Component < ViewComponent::Base
  # A part of the bar. `value` sets its share of the width, `css` gives the
  # background, the color and the size of the text, like a tint. `labels`
  # are the forms of its label from long to short. A part with a value of 0
  # would be a gap, so the bar leaves it out.
  Segment = Data.define(:value, :css, :labels) do
    def initialize(labels: [], **) = super
  end
  public_constant :Segment

  # The parts of a bar without labels, from { css => value }
  #
  #   Ui::ShareBar::Component.segments('bg-sensor-pv' => 62, 'bg-sensor-grid' => 38)
  def self.segments(parts) = parts.map { |css, value| Segment.new(value:, css:) }

  SIZES = {
    thin: 'h-1 gap-px rounded-full lg:h-2',
    small: 'h-2 gap-px rounded-sm',
    medium: 'h-3 gap-px rounded',
    large: 'h-10 gap-0.5 rounded-tile lg:h-12',
  }.freeze
  private_constant :SIZES

  # `label` names the parts for a screen reader, as plain text. `pulse` lets
  # the empty track pulse, while the figures load. In a link, `press` lets a
  # press scale the labels alone, so the bar keeps its shape (see
  # Car::FigureTag#press_class). `class:` goes to the bar.
  def initialize(segments:, label: nil, size: :large, pulse: false, press: false, **html_options)
    super()
    @segments = segments.select { it.value.to_f.positive? }
    @label = label
    @size = size
    @pulse = pulse
    @press = press
    @class = html_options[:class]
  end

  attr_reader :segments, :label

  def bar_classes
    ['flex shrink-0 overflow-hidden', SIZES[@size], track_class, ('animate-pulse motion-reduce:animate-none' if @pulse), @class]
  end

  def track_class
    return 'bg-tile' if @size == :large

    'bg-fill-strong' if segments.empty?
  end

  # Only a bar with labels needs the controller that fits them
  def labels? = segments.any? { it.labels.any? }

  def label_classes = ['flex items-center gap-1.5', ('click-animation' if @press)]

  SEGMENT_CLASS = 'flex min-w-0 items-center justify-center overflow-hidden whitespace-nowrap font-semibold tabular-nums'.freeze
  private_constant :SEGMENT_CLASS

  def segment_classes(segment) = [SEGMENT_CLASS, segment.css]

  # The width of a part is its share of the whole, from its value alone, not
  # from its label. Flex grows with a sum below 1 fill only that part of the
  # bar, so the shares add up to 100, like for the kWh of a short charge.
  def segment_style(segment) = "flex: #{(segment.value.to_f * 100 / total).round(3)} 1 0%"

  def total = @total ||= segments.sum { it.value.to_f }
end
