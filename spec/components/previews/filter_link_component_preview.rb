# @label FilterLink
# @logical_path components/navigation
#
# The chevron beside a value of a row that narrows the list to this value,
# like its year or its category. It shows while the pointer rests on the row
# or while it has the focus, so hover a row to see it. The links lead to the
# list of the cash flows (see PreviewFilterPath).
class FilterLinkComponentPreview < ViewComponent::Preview
  # @label On rows
  # @display max_width 640px
  def default
    rows(CashFlow::Filter.new)
  end

  private

  def rows(filter)
    render_with_template(template: 'filter_link_component_preview/rows', locals: { filter: })
  end
end
