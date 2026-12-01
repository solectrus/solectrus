# @label Section and group headers
# @logical_path components/content
#
# Ui::SectionHeader heads a section of a page, Ui::GroupHeader a group of rows
# in a list, like a month
class HeadersComponentPreview < ViewComponent::Preview
  # @display max_width 560px
  def section_header
    render Ui::SectionHeader::Component.new(title: 'Access for AI')
  end

  # @display max_width 560px
  def group_header
    render Ui::GroupHeader::Component.new(title: 'November 2026', href: '#')
  end
end
