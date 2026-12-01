# A segmented control on the page: a few pages of the same level side
# by side, the current one raised. Items are hashes with :name, :href and
# :current, as the items of Ui::Tabs::Component. It looks the same on white and
# on gray. With `stretch: true`, it takes the full width on a phone, and each
# segment the same part of it, like the switch of a list in its head. An item
# with a :note has a tiny amber dot after its name, like a list with sessions
# to review, and a screen reader reads the note. With `size: :small`, it fits
# into the head of a sheet beside the title (see Ui::SheetPage::Component).
#
# An item with :params is a button that sends a form instead of a link, like
# the switch of the language: `method:` defaults to :patch. The raised
# segment then slides at the tap and stays there while the form is on its
# way (see segment_slide_controller.ts).
class Ui::SegmentedControl::Component < ViewComponent::Base
  ITEM_CLASS =
    'relative rounded-segment text-center font-medium whitespace-nowrap focus-ring'.freeze

  # The padding of the bar and the size of a segment, normal and small. A
  # small one is as tall as the switch of a cell (Theme::Switch::Component),
  # so the controls of one list line up.
  SIZE_CLASSES = {
    normal: { nav: 'rounded-tile p-1.5', item: 'px-4 py-1 text-callout' },
    small: { nav: 'rounded-control p-0.5 gap-0.5', item: 'inline-flex items-center justify-center h-7 px-2.5 text-footnote' },
  }.freeze

  # The track below the segments, also of the switch of a cell
  TRACK_CLASS = 'relative isolate bg-fill'.freeze

  CURRENT_CLASS = 'bg-control-thumb text-fg shadow-sm'.freeze

  OTHER_CLASS = 'text-muted'.freeze
  # The segments of forms slide at the tap and hold while the form is sent
  FORM_DATA = { controller: 'segment-slide', action: 'click->segment-slide#move turbo:before-fetch-request->segment-slide#hold' }.freeze

  private_constant :ITEM_CLASS, :CURRENT_CLASS, :OTHER_CLASS, :FORM_DATA
  public_constant :SIZE_CLASSES, :TRACK_CLASS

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
    tag.nav class: [TRACK_CLASS, 'inline-flex', @size[:nav], ('max-lg:flex max-lg:w-full' if @stretch)],
            'aria-label': @label,
            data: forms? ? FORM_DATA : Ui::OptimisticNav.data(slide: true) do
      safe_join(@items.map { segment(it) })
    end
  end

  private

  def forms? = @items.any? { it[:params] }

  def segment(item)
    return form_segment(item) if item[:params]

    link_to safe_join([item[:name], dot(item[:note])].compact),
            item[:href],
            class: [ITEM_CLASS, @size[:item], item[:current] ? CURRENT_CLASS : OTHER_CLASS, ('max-lg:flex-1 lg:min-w-28' if @stretch)],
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
              class: [ITEM_CLASS, @size[:item], item[:current] ? CURRENT_CLASS : "#{OTHER_CLASS} cursor-pointer", ('max-lg:flex-1 lg:min-w-28' if @stretch)]
  end

  def dot(note)
    return unless note

    safe_join([render(Ui::Dot::Component.new(tone: :attention, size: :small, inline: true, class: 'ml-1.5')), tag.span(", #{note}", class: 'sr-only')])
  end
end
