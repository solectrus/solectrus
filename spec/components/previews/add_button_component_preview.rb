# @label AddButton
# @logical_path components/actions
# @display max_width 100%
#
# The plus on the header of a list that opens the form of a new entry in the
# modal. It shows from lg up only, so it stands in the frame of a desktop. A
# phone has the same action in its title bar.
class AddButtonComponentPreview < ViewComponent::Preview
  include PhoneFrames

  # The width of the breakpoint lg, from which the button shows
  DESKTOP = { width: 1024, height: 120 }.freeze
  private_constant :DESKTOP

  # @label Desktop
  def desktop
    phone_frames({ 'Desktop' => phone_frame(:header) }, size: DESKTOP)
  end

  # @hidden
  # @display bare true
  def header
    render_with_template
  end
end
