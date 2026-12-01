# @label SaveBar
# @logical_path components/feedback
# @display max_width 100%
#
# The save buttons of a page form at the right of the tabs of the desktop:
# a button that discards the changes and the save button. The form-dirty
# controller of the form enables the save button once a field changes, and
# the bar shows only then, so edit the field of a frame to see it. Without
# that controller, the bar stays hidden. It shows from lg up only, so it
# stands in the frame of a desktop. A phone has the save button in its title
# bar.
class SaveBarComponentPreview < ViewComponent::Preview
  include PhoneFrames

  # The width of the breakpoint lg, from which the bar shows
  DESKTOP = { width: 1024, height: 280 }.freeze
  private_constant :DESKTOP

  # A form that holds changes from the start, like one that came back with
  # errors, shows the bar at once
  # @label Desktop
  def desktop
    phone_frames(
      { 'Unchanged' => phone_frame(:page), 'With changes' => phone_frame(:page, variant: 'changed') },
      size: DESKTOP,
    )
  end

  # @hidden
  # @display bare true
  # @display ground canvas
  def page(variant: 'unchanged')
    render_with_template(locals: { changed: variant == 'changed' })
  end
end
