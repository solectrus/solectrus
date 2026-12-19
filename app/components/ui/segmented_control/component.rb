# A segmented control on the page: a few pages of the same level side
# by side, the current one raised. Items are hashes with :name, :href and
# :current, as the items of Ui::Tabs::Component. It looks the same on white and
# on gray. With `stretch: true`, it takes the full width on a phone, and each
# segment the same part of it, like the switch of a list in its head, which
# takes `size: :head`. With `size: :small`, it fits into the head of a sheet
# beside the title (see Ui::SheetPage::Component). An item with an :icon shows it
# before its name, like the switch of the places and the visits.
#
# An item with :params is a button that sends a form instead of a link, like
# the switch of the language: `method:` defaults to :patch. The raised
# segment then slides at the tap and stays there while the form is on its
# way (see segment_slide_controller.ts).
class Ui::SegmentedControl::Component < ViewComponent::Base
  ITEM_CLASS =
    'relative inline-flex items-center justify-center text-center font-medium whitespace-nowrap focus-ring'.freeze

  # The track below the small segments, also of the switch of a cell
  TRACK_CLASS = 'relative isolate bg-fill'.freeze

  # The track below the normal segments, deeper than the ground around it
  RECESSED_TRACK_CLASS = 'relative isolate bg-control-track ring-1 ring-inset ring-control-track-edge'.freeze
  private_constant :RECESSED_TRACK_CLASS

  # The track, its padding and the size of a segment. The corner of a segment
  # is about the corner of the track less its padding. A normal one stands
  # among the fields of a form (see Price::Kind::Component). A `head` one
  # stands in the head of a list (see Car::ListBox::Component): its text has
  # the size of the sums beside it, and on the desktop it is as tall as the
  # buttons beside it (`:control` of Ui::Button::Component). A small one is as
  # tall as the switch of a cell (Theme::Switch::Component), so the controls of
  # one list line up.
  SIZE_CLASSES = {
    normal: {
      track: RECESSED_TRACK_CLASS,
      nav: 'rounded-tile p-1.25',
      item: 'gap-2 rounded-control px-4 py-1.5 text-callout lg:text-body',
    },
    head: {
      track: RECESSED_TRACK_CLASS,
      nav: 'rounded-tile p-1.25 lg:rounded-control lg:p-1',
      item: 'gap-2 rounded-control px-4 py-1.5 text-callout lg:h-7 lg:rounded-segment lg:px-3 lg:py-0 lg:text-body',
    },
    small: { track: TRACK_CLASS, nav: 'rounded-control p-0.5 gap-0.5', item: 'h-7 rounded-segment px-2.5 text-footnote' },
  }.freeze

  CURRENT_CLASS = 'bg-control-thumb text-fg shadow-sm'.freeze

  OTHER_CLASS = 'text-muted'.freeze

  # A segment of a strip of radio buttons, raised like CURRENT_CLASS while
  # its radio is checked (see Theme::Switch::Component). The keyboard focus
  # rings the segment, as the radio is hidden.
  RADIO_CLASS =
    'text-muted has-[:checked]:bg-control-thumb has-[:checked]:text-fg has-[:checked]:shadow-sm ' \
    'has-[:focus-visible]:ring-2 has-[:focus-visible]:ring-focus'.freeze

  # The segments of forms slide at the tap and hold while the form is sent
  FORM_DATA = { controller: 'segment-slide', action: 'click->segment-slide#move turbo:before-fetch-request->segment-slide#hold' }.freeze

  private_constant :ITEM_CLASS, :CURRENT_CLASS, :OTHER_CLASS, :FORM_DATA
  public_constant :SIZE_CLASSES, :TRACK_CLASS, :RADIO_CLASS

  def initialize(items:, label:, stretch: false, size: :normal)
    super()
    @items = items
    @label = label
    @stretch = stretch
    @size = SIZE_CLASSES[size]
  end

  # The raised segment moves to the tapped one at once and slides there, as
  # the period tabs
  def call
    tag.nav class: [@size[:track], 'inline-flex', @size[:nav], ('max-lg:flex max-lg:w-full' if @stretch)],
            'aria-label': @label,
            data: forms? ? FORM_DATA : Ui::OptimisticNav.data(slide: true) do
      safe_join(@items.map { segment(it) })
    end
  end

  private

  def forms? = @items.any? { it[:params] }

  def segment(item)
    return form_segment(item) if item[:params]

    link_to safe_join([item_icon(item[:icon]), item[:name]].compact),
            item[:href],
            class: [ITEM_CLASS, @size[:item], item[:current] ? CURRENT_CLASS : OTHER_CLASS, ('max-lg:flex-1' if @stretch)],
            'aria-current': ('page' if item[:current])
  end

  # The current segment would send the choice that holds already, so it is
  # disabled. A screen reader hears it as the current one, not only as dimmed.
  def form_segment(item)
    button_to item[:name],
              item[:href],
              method: item[:method] || :patch,
              params: item[:params],
              disabled: item[:current],
              'aria-current': ('true' if item[:current]),
              data: { segment_slide_target: 'segment' },
              class: [ITEM_CLASS, @size[:item], item[:current] ? CURRENT_CLASS : "#{OTHER_CLASS} cursor-pointer", ('max-lg:flex-1' if @stretch)]
  end

  def item_icon(name)
    icon(name) if name
  end
end
