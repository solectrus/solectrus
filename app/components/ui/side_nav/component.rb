# The sections of a part of the app, like the settings, in a column at the
# side of the desktop, below the name of that part. They stand in groups, as
# on the page of the sections on a phone. The current section shows its pages
# below it, each with a URL of its own. The column stays in view while the
# page scrolls. The current page is marked in a tint of its text color. A head
# above the content names the page and holds its actions, like the button for
# a new entry. A phone shows the content alone and reaches the sections and
# the pages by a drill-down (see Ui::NavList::Component).
class Ui::SideNav::Component < ViewComponent::Base
  # The buttons at the right of the head, like Ui::AddButton::Component
  renders_one :actions

  # groups: [[{ name:, href:, icon:, current:, items: }]], a section links to
  # its desktop_href if it has one. items are the pages of the current
  # section, [{ name:, href:, title: }], the title heads the content and falls
  # back to the name. label names the part of the app, like the settings, above
  # the sections.
  def initialize(groups:, label:)
    super()
    @groups = groups
    @label = label
  end

  attr_reader :groups, :label

  def heading_id = 'side-nav-heading'

  # The pages below a section: those of the current one, if it has several
  def pages(section)
    section[:current] && section[:items]&.many? ? section[:items] : []
  end

  def current?(page) = helpers.current_page?(page[:href])

  # The title of the current page, or the name of the current section
  def title
    section = groups.flatten.find { it[:current] }
    return unless section

    page = pages(section).find { current?(it) }
    page ? page[:title] || page[:name] : section[:name]
  end

  # A current section of one page is marked as the page. A section with pages
  # takes the color of the marking, which its current page wears.
  def section_class(section)
    look =
      if !section[:current] then IDLE
      elsif pages(section).empty? then CURRENT
      else 'font-semibold text-on-selected'
      end
    "#{BASE} gap-3 #{look}"
  end

  # A current section of one page is the page, one with pages contains it
  def section_current(section)
    return unless section[:current]

    pages(section).empty? ? 'page' : 'true'
  end

  # The pages stand below the name of their section, past the line that
  # joins them to it (see the template)
  def page_class(page) = "#{BASE} #{current?(page) ? CURRENT : IDLE}"

  # The current link wears the marking in the color of its text, as the line
  # to the pages does. The ground of a selection is as light as the column
  # and would not show. While a form of the page has changes, the other links
  # dim and take no clicks. A link is positioned, so it paints over the
  # marking that slides below it (see the controller).
  BASE = 'relative flex items-center py-2 px-3 rounded-control'.freeze
  CURRENT = 'font-semibold bg-on-selected/10 text-on-selected'.freeze
  IDLE = 'font-medium text-fg-secondary hover:bg-fill-strong hover:text-fg ' \
         'in-[body:has([data-form-dirty-submit]:enabled)]:opacity-40 ' \
         'in-[body:has([data-form-dirty-submit]:enabled)]:pointer-events-none'.freeze
  private_constant :BASE, :CURRENT, :IDLE
end
