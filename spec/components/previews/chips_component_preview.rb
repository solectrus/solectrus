# @label Chips
# @logical_path components/navigation
#
# The choices of a filter of the page, the current one filled
class ChipsComponentPreview < ViewComponent::Preview
  # @display max_width 420px
  def default
    render Ui::Chips::Component.new(
      label: 'Car',
      items: [
        { name: 'All cars', href: '#', current: true },
        { name: 'Model 3', href: '#' },
        { name: 'Zoe', href: '#' },
      ],
    )
  end
end
