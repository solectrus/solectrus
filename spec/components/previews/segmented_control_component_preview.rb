# @label SegmentedControl
# @logical_path components/navigation
#
# Pages of the same level side by side, the current one raised
class SegmentedControlComponentPreview < ViewComponent::Preview
  def default
    render Ui::SegmentedControl::Component.new(label: 'Timeframe', items:)
  end

  # Full width on a phone, with a note on a segment
  # @display max_width 390px
  def stretch_with_note
    render Ui::SegmentedControl::Component.new(
      label: 'Sessions',
      stretch: true,
      items: [{ name: 'All', href: '#', current: true }, { name: 'To review', href: '#', note: '2 sessions' }],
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
