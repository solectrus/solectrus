# @label CloseButton
# @logical_path components/actions
class CloseButtonComponentPreview < ViewComponent::Preview
  def default
    render Ui::CloseButton::Component.new(label: 'Close')
  end
end
