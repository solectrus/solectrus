# A bar that shows a share, like the progress of a charge or the share of a
# source. `value` is the share from 0 to 1. `color` is the class of the bar,
# `bg-accent` by default, or a sensor color like `bg-sensor-pv`. `label:`
# names it for a screen reader. `size` sets the height: `:medium` (8px)
# or `:large` (12px).
#
#   = render Ui::Meter::Component.new(value: 0.62, color: 'bg-sensor-pv', label: 'PV share')
class Ui::Meter::Component < ViewComponent::Base
  SIZES = { medium: 'h-2', large: 'h-3' }.freeze
  private_constant :SIZES

  def initialize(value:, label:, color: 'bg-accent', size: :medium, **html_options)
    super()
    @value = value.to_f.clamp(0.0, 1.0)
    @label = label
    @color = color
    @size = SIZES[size]
    @html_options = html_options
  end

  def call
    tag.div(
      **@html_options,
      class: ['w-full overflow-hidden rounded-full bg-line', @size, @html_options[:class]],
      role: 'meter',
      aria: { label: @label, valuemin: 0, valuemax: 100, valuenow: percent },
    ) do
      tag.div(class: ['h-full rounded-full', @color], style: "width: #{percent}%")
    end
  end

  private

  def percent = (@value * 100).round(1)
end
