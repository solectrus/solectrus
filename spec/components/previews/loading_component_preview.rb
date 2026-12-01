# @label Loading
# @logical_path components/feedback
class LoadingComponentPreview < ViewComponent::Preview
  def default
    render Ui::Loading::Component.new
  end
end
