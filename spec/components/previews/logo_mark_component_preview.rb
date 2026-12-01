# @label LogoMark
# @logical_path components/content
#
# The mark of the logo, the flash in a circle. Its class sets the size and
# the color.
class LogoMarkComponentPreview < ViewComponent::Preview
  def default
    render Ui::LogoMark::Component.new(class: 'size-20 fill-link')
  end
end
