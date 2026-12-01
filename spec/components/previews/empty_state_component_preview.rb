# @label EmptyState
# @logical_path components/feedback
#
# A list, a map or a chart without content
class EmptyStateComponentPreview < ViewComponent::Preview
  def large
    render Ui::EmptyState::Component.new(
      icon: 'charging-station',
      title: 'No charging sessions',
      text: 'A session shows here after the first charge.',
    )
  end

  def small
    render Ui::EmptyState::Component.new(icon: 'chart-line', title: 'No data for this day', size: :small)
  end

  # A state that is normal, like a day without a drive
  def slashed
    render Ui::EmptyState::Component.new(icon: 'car', title: 'No drive on this day', slashed: true, size: :small)
  end

  # @label Playground
  # @param title
  # @param text textarea
  # @param icon select [car, charging-station, chart-line, location-dot, message, check]
  # @param size select [large, small]
  # @param slashed toggle
  def playground(title: 'No charging session yet', text: 'A charge of the wallbox shows here.', icon: 'charging-station', size: 'large', slashed: false)
    render Ui::EmptyState::Component.new(icon:, title:, text: text.presence, size: size.to_sym, slashed:)
  end
end
