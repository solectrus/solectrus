# @label FormPage
# @logical_path components/containers
# @display max_width 100%
#
# The form of one entry of a list, like a price. The preview shows it as a
# page of its own, one level below its list: the title bar names it on a
# phone, a heading from lg up. In the app, a request of the modal frame shows
# the same form in the modal of the desktop or in the tall sheet of a phone,
# with the title mark beside the title. The preview makes no such request.
class FormPageComponentPreview < ViewComponent::Preview
  include PhoneFrames

  VARIANTS = {
    'title' => 'Title',
    'subtitle' => 'Subtitle in place of the title',
  }.freeze
  private_constant :VARIANTS

  # The width of the breakpoint lg, from which the heading shows
  DESKTOP = { width: 1024, height: 560 }.freeze
  private_constant :DESKTOP

  # @label Phones
  def phones
    phone_frames(frames, size: { width: 390, height: 640 })
  end

  # @label Desktop
  def desktop
    phone_frames(frames, size: DESKTOP)
  end

  # @hidden
  # @display bare true
  # @display ground canvas
  def page(variant: 'title')
    render_with_template(locals: { subtitle: ('Electricity from the grid' if variant == 'subtitle') })
  end

  private

  def frames = VARIANTS.to_h { |variant, label| [label, phone_frame(:page, variant:)] }
end
