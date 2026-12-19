# @label AddButton
# @logical_path components/actions
# @display max_width 100%
#
# The plus that opens the form of a new entry in the modal, like in the head of
# a list or of the settings. It shows from lg up only, so it stands in the
# frame of a desktop. A phone has the same action in its title bar.
class AddButtonComponentPreview < ViewComponent::Preview
  include PhoneFrames

  # The width of the breakpoint lg, from which the button shows
  DESKTOP = { width: 1024, height: 120 }.freeze
  private_constant :DESKTOP

  # @label Desktop
  def desktop
    phone_frames({ 'Page' => phone_frame(:card) }, size: DESKTOP)
  end

  # @hidden
  # @display bare true
  def card
    render_with_template
  end
end
