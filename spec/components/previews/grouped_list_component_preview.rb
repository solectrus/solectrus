# @label GroupedList
# @logical_path components/containers
#
# Cells in a card with a header and a footer, like the settings of a phone.
# A cell is a link, a button, a control or a state.
class GroupedListComponentPreview < ViewComponent::Preview
  # @label Links and buttons
  # @display ground canvas
  # @display max_width 480px
  def default
    render Ui::GroupedList::Component.new(header: 'System', footer: 'The footer explains the group below its cells.') do |list|
      list.with_cell(name: 'Settings', icon: 'gear', href: '#')
      list.with_cell(name: 'Notifications', icon: 'message', href: '#', badge_count: 3)
      list.with_cell(name: 'Prices', icon: 'file-invoice', href: '#', dot: true)
      list.with_cell(name: 'About', icon: 'circle-info', href: 'https://example.com')
      list.with_cell(name: 'Log out', icon: 'arrow-right-from-bracket', href: '#', destructive: true)
    end
  end

  # @label Controls and states
  # @display ground canvas
  # @display max_width 480px
  def controls
    render_with_template
  end
end
