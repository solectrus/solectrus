# @label SegmentedControl
# @logical_path components/navigation
#
# Pages of the same level side by side, the current one raised
class SegmentedControlComponentPreview < ViewComponent::Preview
  def default
    render Ui::SegmentedControl::Component.new(label: 'Timeframe', items:)
  end

  # In the head of a list, with the full width on a phone
  # @display max_width 390px
  def stretch
    render Ui::SegmentedControl::Component.new(
      label: 'Places',
      size: :head,
      stretch: true,
      items: [{ name: 'Destinations', icon: 'location-dot', href: '#', current: true }, { name: 'Visits', icon: 'calendar', href: '#' }],
    )
  end

  # In the head of a sheet
  def small
    render Ui::SegmentedControl::Component.new(label: 'View', size: :small, items: items.first(2))
  end

  private

  def items
    [
      { name: 'Day', href: '#' },
      { name: 'Week', href: '#' },
      { name: 'Month', href: '#', current: true },
      { name: 'Year', href: '#' },
    ]
  end
end
