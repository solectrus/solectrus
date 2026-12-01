# @label NavList
# @logical_path components/navigation
#
# The list of the pages of a section, like the settings: a grouped list on a
# phone, the column beside the content on a desktop.
class NavListComponentPreview < ViewComponent::Preview
  # @display ground canvas
  # @display max_width 480px
  def default
    render Ui::NavList::Component.new(
      label: 'Settings',
      items: [
        { name: 'General', href: '#', icon: 'gear' },
        { name: 'Sensors', href: '#', icon: 'sliders' },
        { name: 'Payments', href: '#', icon: 'piggy-bank' },
      ],
    )
  end
end
