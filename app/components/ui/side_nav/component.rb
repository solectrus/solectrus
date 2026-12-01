# The navigation on the side of a page with pages of its own, like the cars
# and their places in the settings. Each item links to a URL of its own. The
# navigation stays in view at the side while the page scrolls, in a tinted
# column. The title of the current page heads the content. A phone shows no
# such navigation, and neither does a single page.
class Ui::SideNav::Component < ViewComponent::Base
  # items: [{ name:, href:, title: }], the title heads the content and falls
  # back to the name
  def initialize(items:)
    super()
    @items = items
  end

  attr_reader :items

  def current?(item) = helpers.current_page?(item[:href])

  def current_item = items.find { current?(it) }

  # Each page is a tab that reaches to the border of the column. The current
  # one covers the border and merges into the content beside it.
  def link_class(item)
    base = 'flex py-2 px-3 border-y border-l rounded-l-control'

    if current?(item)
      "#{base} -mr-px font-semibold bg-page text-on-selected border-line"
    else
      "#{base} font-medium border-transparent text-fg-secondary hover:bg-fill-strong hover:text-fg"
    end
  end
end
