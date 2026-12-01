# @label Flash
# @logical_path components/feedback
# @display bare true
#
# The message after an action, like "Saved". Its controller slides it in at
# the lower edge of the screen and removes it after two seconds. A notice is
# green, an alert is red. The button of the preview shows the message again.
class FlashComponentPreview < ViewComponent::Preview
  # @label Notice
  def default
    message(notice: 'Price saved')
  end

  # @label Alert
  def alert
    message(alert: 'The connection to InfluxDB failed')
  end

  # @label Long text
  def long_text
    message(notice: 'The summaries of all days are built again. This takes a few minutes, and the charts show the new figures afterwards.')
  end

  private

  def message(notice: nil, alert: nil)
    render_with_template(template: 'flash_component_preview/message', locals: { notice:, alert: })
  end
end
