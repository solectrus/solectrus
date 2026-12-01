# @label LazyRows
# @logical_path components/feedback
#
# The rows of one page of a list, and a spinner at their end while a next
# page follows. In the app, the spinner is a Turbo frame that loads the next
# page when it comes into view. The preview has no next page to load, so the
# spinner stays.
class LazyRowsComponentPreview < ViewComponent::Preview
  # The page of a list as Pagy gives it, without an address for the next
  # page, so the frame of the spinner loads nothing
  Page = Data.define(:page, :next) do
    def page_url(_page) = nil
  end
  private_constant :Page

  # @label With a next page
  # @display max_width 640px
  def default
    rows(Page.new(page: 1, next: 2))
  end

  # @label Last page
  # @display max_width 640px
  def last_page
    rows(Page.new(page: 3, next: nil))
  end

  private

  def rows(pagy, frame: false)
    render_with_template(template: 'lazy_rows_component_preview/rows', locals: { pagy:, frame: })
  end
end
