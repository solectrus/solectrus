# @label SideNav
# @logical_path components/navigation
# @display max_width 100%
#
# The pages of the same level in a column at the side of the desktop. A phone
# shows the content alone.
class SideNavComponentPreview < ViewComponent::Preview
  def default
    render(
      Ui::SideNav::Component.new(
        items: [
          { name: 'Model 3', href: '/rails/view_components/side_nav_component/default', title: 'Model 3' },
          { name: 'Zoe', href: '#', title: 'Zoe' },
          { name: 'Places', href: '#', title: 'Places' },
        ],
      ),
    ) { 'The content of the current page' }
  end
end
