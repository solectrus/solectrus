# @label ActionRequired
# @logical_path frame
class ActionRequiredComponentPreview < ViewComponent::Preview
  # @!group Overview

  # @label Not registered yet
  def unregistered
    render ActionRequired::Component.new(
             registration_status: 'unregistered',
           )
  end

  # @label Unknown
  def unknown
    render ActionRequired::Component.new(
             registration_status: 'unknown',
           )
  end

  # @!endgroup
end
