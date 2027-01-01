# Info icon with a rich-HTML tooltip, used wherever a figure needs a sentence of
# explanation without spending layout on it. The hint text is split into
# paragraphs on blank lines (\n\n), so long hints stay readable. The lines of
# a paragraph that start with "- " form a list below its other lines.
#
# The tooltip controller sits on the wrapper, not on the <i>: Font Awesome
# replaces the <i> with an <svg> and discards its children, so the hidden
# html-target must be a sibling of the icon. The wrapper also carries the
# positioning, so it has a real bounding box for the tooltip to anchor to.
#
# The icon is a button, so the keyboard reaches it and its focus opens the
# tooltip. A screen reader reads the hint as the description of the button.
class Ui::InfoIcon::Component < ViewComponent::Base
  # Muted, unobtrusive - right for a corner of a stat tile, where the icon must
  # not compete with the figure, but at 3:1 as a control needs it. Callers placing it among real controls pass
  # their own so it carries the same weight as its neighbours.
  DEFAULT_ICON_CLASS = 'text-muted'.freeze
  public_constant :DEFAULT_ICON_CLASS

  # `icon_name` takes another icon, like a lock for data that only the admin
  # sees
  def initialize(
    text:,
    position: 'absolute bottom-2 right-2',
    icon_class: DEFAULT_ICON_CLASS,
    icon_name: 'circle-info'
  )
    super()
    @text = text
    @position = position
    @icon_class = icon_class
    @icon_name = icon_name
  end

  attr_reader :text, :position, :icon_class, :icon_name

  # cursor-help rather than the caller's cursor: this is a hover target, never
  # a click target, whatever shape it is given.
  def wrapper_class
    "#{position} cursor-help touch-target"
  end

  def hint_id = @hint_id ||= "info-#{SecureRandom.hex(4)}"

  def full_icon_class
    "font-normal normal-case #{icon_class}"
  end

  # [[lead, items], ...]: the text of each paragraph without its list, and
  # the items of its list
  def paragraphs
    text.split("\n\n").map do |paragraph|
      items, lines = paragraph.lines(chomp: true).partition { it.start_with?('- ') }
      [lines.join(' '), items.map { it.delete_prefix('- ') }]
    end
  end
end
