# @label SideNav
# @logical_path components/navigation
# @display max_width 100%
#
# The sections in their groups in a column at the side of the desktop, with
# the pages of the current section below it. The head of the content names the
# current page and holds its action. A phone shows the content alone.
class SideNavComponentPreview < ViewComponent::Preview
  # The current page is the one that Lookbook shows the preview on
  CURRENT = '/lookbook/preview/components/navigation/side_nav/default'.freeze
  private_constant :CURRENT

  def default
    render_with_template(locals: { groups: })
  end

  private

  def groups
    [
      [
        { name: 'PV system', href: '#', icon: 'solar-panel' },
        {
          name: 'Cars',
          href: CURRENT,
          icon: 'car',
          current: true,
          items: [
            { name: 'Vehicles', href: CURRENT, title: 'Vehicles' },
            { name: 'Places', href: '#', title: 'Places' },
          ],
        },
      ],
      [{ name: 'System', href: '#', icon: 'gear' }],
    ]
  end
end
