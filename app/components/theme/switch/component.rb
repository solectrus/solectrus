# A choice of the look as a strip of radio buttons, the checked one raised like
# the segment of a segmented control. The Stimulus controller of the caller
# reads and writes the choice: each radio is its target `input`, and a click
# calls the action named like the value of the radio. `cell: true` gives the
# strip the size of a segmented control, for the cell of a grouped list.
#
#   = render Theme::Switch::Component.new(name: 'theme', controller: 'theme--selector--component') do |switch|
#     - switch.with_option(value: 'dark', title: t('.dark')) do
#       = icon 'moon'
class Theme::Switch::Component < ViewComponent::Base
  FORM_CLASS = "#{Ui::SegmentedControl::Component::TRACK_CLASS} flex items-center".freeze

  # The tooltip opens above, as the strip stands at the foot of the side
  # panel. The keyboard focus rings the segment, as the radio is hidden.
  SEGMENT_CLASS =
    'relative touch-target flex items-center justify-center rounded-segment cursor-pointer transition-colors ' \
    'text-muted has-[:checked]:bg-control-thumb has-[:checked]:text-fg has-[:checked]:shadow-sm ' \
    'has-[:focus-visible]:ring-2 has-[:focus-visible]:ring-focus'.freeze

  SIZE_CLASSES = {
    normal: { form: 'justify-evenly w-40 p-2 rounded-tile', segment: 'h-10 px-2' },
    cell: {
      form: Ui::SegmentedControl::Component::SIZE_CLASSES[:small][:nav],
      segment: 'h-7 px-2.5',
    },
  }.freeze

  private_constant :FORM_CLASS, :SEGMENT_CLASS, :SIZE_CLASSES

  renders_many :options, ->(value:, title:, &block) { segment(value, title, &block) }

  def initialize(name:, controller:, cell: false)
    super()
    @name = name
    @controller = controller
    @size = SIZE_CLASSES[cell ? :cell : :normal]
  end

  def call
    tag.form(
      safe_join(options),
      class: [FORM_CLASS, @size[:form]],
      data: { controller: "#{@controller} segment-slide", action: 'click->segment-slide#move' },
    )
  end

  private

  def segment(value, title, &)
    tag.label(
      class: [SEGMENT_CLASS, @size[:segment]],
      title:,
      data: { controller: 'tooltip', tooltip_placement_value: 'top', segment_slide_target: 'segment' },
    ) do
      safe_join([radio(value, title), capture(&)])
    end
  end

  def radio(value, label)
    tag.input(
      type: 'radio',
      name: @name,
      value:,
      class: 'sr-only',
      aria: { label: },
      data: { action: "#{@controller}##{value}", "#{@controller}-target": 'input' },
    )
  end
end
