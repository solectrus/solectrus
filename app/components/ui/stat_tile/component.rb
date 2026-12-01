# A figure with its label, centered on a soft tile (`ui-tile`), like the
# coefficient of performance of the heat pump or the year of the payback.
# The content is the figure, often a Sensor::Value. `size: :small` is for a
# row of many tiles, with the label above a small figure. `:medium` puts the
# label below a larger figure, for a row of tiles that reads by its figures.
# The label can hold an InfoIcon. The `note` slot adds a line below the
# figure, like the period it covers.
#
#   = render Ui::StatTile::Component.new(label: 'COP') { '3.4' }
class Ui::StatTile::Component < ViewComponent::Base
  FIGURE = {
    small: 'text-headline lg:text-title-2 font-semibold',
    medium: 'text-headline md:text-title-2 leading-none',
  }.freeze
  private_constant :FIGURE

  # A row of many small tiles sits closer. Its label can take two lines, so
  # the figure goes to the bottom and the figures of a row stay level.
  LAYOUT = { small: 'justify-between px-2 py-2', medium: 'px-2 py-3' }.freeze
  private_constant :LAYOUT

  # A wide window gives a row of small tiles the room for a larger label
  LABEL = { small: 'xl:text-callout', medium: nil }.freeze
  private_constant :LABEL

  renders_one :note

  def initialize(label:, size: :medium, **html_options)
    super()
    @label = label
    @size = size
    @html_options = html_options
  end

  def call
    tag.div(**@html_options, class: ['ui-tile relative flex min-w-0 flex-col items-center gap-1 text-center', LAYOUT[@size], @html_options[:class]]) do
      lines = label_below? ? [figure_tag, label_tag] : [label_tag, figure_tag]
      safe_join([*lines, (tag.span(note, class: 'text-footnote text-muted') if note?)].compact)
    end
  end

  private

  def label_below? = @size == :medium

  # Below the figure, both lines sit close, so a row of tiles stays low. Above
  # it, a long label wraps instead of losing its end.
  def label_tag
    tag.span(@label, class: ['w-full ui-caption', LABEL[@size], label_below? ? 'truncate leading-tight' : 'text-balance'])
  end

  def figure_tag
    tag.span(content, class: ['w-full tabular-nums text-fg', FIGURE[@size]])
  end
end
